" Automated test suite for nodecode.vim (runs in both Vim 8+/9+ and Neovim)

let s:repo_root = fnamemodify(expand('<sfile>:p'), ':h:h')
let &runtimepath = s:repo_root . ',' . &runtimepath
runtime plugin/nodecode.vim

let s:passed = 0
let s:failed = 0
let s:errors = []

function! s:assert_equal(expected, actual, label) abort
  if a:expected ==# a:actual
    let s:passed += 1
  else
    let s:failed += 1
    call add(s:errors, printf('FAIL [%s]: expected %s, got %s', a:label, string(a:expected), string(a:actual)))
  endif
endfunction

function! s:assert_true(cond, label) abort
  if a:cond
    let s:passed += 1
  else
    let s:failed += 1
    call add(s:errors, printf('FAIL [%s]: condition was falsy', a:label))
  endif
endfunction

function! s:run_all() abort
  " 1. Commands and Plug mappings registered
  for l:cmd in ['Nodecode', 'NodecodeToggle', 'NodecodeContinue', 'NodecodeResume', 'NodecodeSend', 'NodecodeAsk', 'NodecodeQuickfix', 'NodecodeWeb', 'NodecodeCheck']
    call s:assert_equal(2, exists(':' . l:cmd), 'command :' . l:cmd)
  endfor

  call s:assert_equal(0, hasmapto('<Plug>(nodecode-toggle)', 'n'), 'no default keybinding clobber')
  call s:assert_true(!empty(maparg('<Plug>(nodecode-toggle)', 'n')), 'Plug toggle mapping')
  call s:assert_true(!empty(maparg('<Plug>(nodecode-send)', 'x')), 'Plug visual send mapping')
  call s:assert_true(!empty(maparg('<Plug>(nodecode-ask)', 'x')), 'Plug visual ask mapping')
  call s:assert_true(!empty(maparg('<Plug>(nodecode-quickfix)', 'n')), 'Plug quickfix mapping')

  " 2. Helptags generation clean
  try
    execute 'helptags ' . fnameescape(s:repo_root . '/doc')
    call s:assert_true(filereadable(s:repo_root . '/doc/tags'), 'helptags generated doc/tags')
    call delete(s:repo_root . '/doc/tags')
  catch
    let s:failed += 1
    call add(s:errors, 'FAIL [helptags]: ' . v:exception)
  endtry

  " 3. Argument builder respects options
  unlet! g:nodecode_bin g:nodecode_profile g:nodecode_provider g:nodecode_model g:nodecode_effort g:nodecode_extra_args
  call s:assert_equal(['nodecode'], nodecode#build_args(), 'default args')

  let g:nodecode_bin = '/opt/bin/nodecode'
  let g:nodecode_profile = 'sec'
  let g:nodecode_provider = 'nodecode'
  let g:nodecode_model = 'nodecode-cyber-v1'
  let g:nodecode_effort = 'high'
  let g:nodecode_extra_args = ['--ephemeral']
  call s:assert_equal(
        \ ['/opt/bin/nodecode', '-p', 'sec', '--provider', 'nodecode', '--model', 'nodecode-cyber-v1', '--effort', 'high', '--ephemeral', '-c'],
        \ nodecode#build_args(['-c']),
        \ 'full configured args')
  unlet! g:nodecode_bin g:nodecode_profile g:nodecode_provider g:nodecode_model g:nodecode_effort g:nodecode_extra_args

  " 4. File & line-range reference formatting
  let l:cwd = getcwd()
  call s:assert_equal('@src/main.lisp', nodecode#format_reference(l:cwd . '/src/main.lisp', 0, 1, 1), 'file ref without range')
  call s:assert_equal('@src/main.lisp#L12', nodecode#format_reference(l:cwd . '/src/main.lisp', 1, 12, 12), 'single line ref')
  call s:assert_equal('@src/main.lisp#L10-L24', nodecode#format_reference(l:cwd . '/src/main.lisp', 1, 10, 24), 'multi-line ref')
  call s:assert_equal('', nodecode#format_reference('', 0, 0, 0), 'empty path ref')

  " 5. Quickfix formatting
  let l:qf = [
        \ {'filename': l:cwd . '/app.py', 'lnum': 42, 'col': 5, 'type': 'E', 'text': 'undefined variable foo', 'valid': 1},
        \ {'filename': l:cwd . '/app.py', 'lnum': 88, 'col': 0, 'type': 'w', 'text': 'unused import bar', 'valid': 1},
        \ {'filename': '', 'lnum': 0, 'col': 0, 'type': '', 'text': '', 'valid': 0},
        \ ]
  let l:formatted = nodecode#format_quickfix(l:qf, '')
  call s:assert_equal(
        \ "Fix these diagnostics:\n- app.py:42:5 [E] undefined variable foo\n- app.py:88 [W] unused import bar",
        \ l:formatted,
        \ 'quickfix formatting')

  let l:custom = nodecode#format_quickfix(l:qf, 'Explain these errors')
  call s:assert_true(l:custom =~# '^Explain these errors\n', 'quickfix custom prompt')

  " 6. Loopback URL validation (security)
  call s:assert_equal(1, nodecode#is_loopback_url('http://127.0.0.1:41234/#secret'), 'loopback 127.0.0.1')
  call s:assert_equal(1, nodecode#is_loopback_url('http://localhost:8080/ui'), 'loopback localhost')
  call s:assert_equal(1, nodecode#is_loopback_url('http://[::1]:9000'), 'loopback ipv6')
  call s:assert_equal(0, nodecode#is_loopback_url('https://evil.example.com:443/'), 'reject remote domain')
  call s:assert_equal(0, nodecode#is_loopback_url('http://127.0.0.1.evil.com:80/'), 'reject spoofed host')
  call s:assert_equal(0, nodecode#is_loopback_url('javascript:alert(1)'), 'reject js scheme')

  " 7. Version parser & check with mock executable
  call s:assert_equal('nodecode 0.1.20+cd3f6f56f', nodecode#parse_version("\nnodecode 0.1.20+cd3f6f56f\n"), 'parse_version')

  let l:mock = tempname()
  let l:log = tempname()
  call writefile([
        \ '#!/bin/sh',
        \ 'if [ "$1" = "--version" ]; then echo "nodecode 0.1.20+test"; exit 0; fi',
        \ 'printf "%s\n" "$@" > ' . shellescape(l:log),
        \ 'sleep 2',
        \ ], l:mock)
  call system(['chmod', '+x', l:mock])
  let g:nodecode_bin = l:mock

  let l:chk = nodecode#check()
  call s:assert_equal(1, l:chk.executable, 'check finds mock binary')
  call s:assert_equal('nodecode 0.1.20+test', l:chk.version, 'check reads mock version')

  " 8. Terminal open, running check, send_keys, toggle, and fresh send
  if nodecode#has_terminal()
    call nodecode#reset_state()
    let l:buf = nodecode#open('', 0)
    call s:assert_true(l:buf > 0, 'terminal opened valid buffer')
    sleep 150m
    call s:assert_equal(1, nodecode#is_running(), 'terminal job is running')
    call s:assert_equal(1, nodecode#send_keys('hello'), 'send_keys succeeds')
    call s:assert_equal(0, nodecode#toggle(), 'toggle hides visible window')
    call s:assert_equal(-1, bufwinnr(l:buf), 'buffer hidden after toggle')
    call s:assert_equal(l:buf, nodecode#toggle(), 'toggle restores same buffer')
    call s:assert_true(bufwinnr(l:buf) != -1, 'buffer visible after second toggle')
    silent! execute 'bdelete! ' . l:buf
    call nodecode#reset_state()

    " Test fresh-session send with file + visual line range
    execute 'edit ' . fnameescape(s:repo_root . '/README.md')
    let l:sent = nodecode#send(1, 1, 5, 'review intro')
    call s:assert_equal(1, l:sent, 'fresh NodecodeSend returns 1')
    sleep 150m
    let l:logged = filereadable(l:log) ? readfile(l:log) : []
    call s:assert_equal(['@README.md', '--', 'Lines 1-5 of README.md: review intro'], l:logged, 'fresh send passes @file and line range prompt')
    silent! execute 'bdelete! ' . nodecode#bufnr()
    call nodecode#reset_state()
  endif

  call delete(l:mock)
  call delete(l:log)
  unlet! g:nodecode_bin

  " 9. Missing binary check fails gracefully
  let g:nodecode_bin = 'definitely-nonexistent-nodecode-bin-xyz'
  let l:bad = nodecode#check()
  call s:assert_equal(0, l:bad.ok, 'missing binary returns ok=0')
  call s:assert_equal(0, l:bad.executable, 'missing binary returns executable=0')
  unlet! g:nodecode_bin
endfunction

call s:run_all()

let s:engine = has('nvim') ? 'neovim' : 'vim'
let s:summary = printf('[%s] %d passed, %d failed', s:engine, s:passed, s:failed)
if has('nvim')
  call chansend(v:stderr, s:summary . "\n")
  for s:err in s:errors
    call chansend(v:stderr, s:err . "\n")
  endfor
else
  call writefile([s:summary] + s:errors, '/dev/stderr')
endif

if s:failed > 0
  cquit!
else
  qall!
endif
