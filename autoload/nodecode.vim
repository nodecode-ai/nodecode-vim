" autoload/nodecode.vim - Core implementation for nodecode.vim
" Maintainer: Foresight Labs <hi@nodecode.ai>
" License:    MIT

let s:save_cpo = &cpoptions
set cpoptions&vim

let s:state = {
      \ 'bufnr': -1,
      \ 'job_id': -1,
      \ }

function! s:opt(name, default) abort
  return get(g:, 'nodecode_' . a:name, a:default)
endfunction

function! s:warn(msg) abort
  echohl WarningMsg
  echomsg '[nodecode] ' . a:msg
  echohl None
endfunction

" system() accepts a List only from Vim 9.2 on; build one escaped command line instead.
function! s:cmd(argv) abort
  return join(map(copy(a:argv), 'shellescape(v:val)'), ' ')
endfunction

function! s:info(msg) abort
  echomsg '[nodecode] ' . a:msg
endfunction

function! nodecode#bin() abort
  let l:bin = s:opt('bin', 'nodecode')
  return empty(l:bin) ? 'nodecode' : l:bin
endfunction

function! nodecode#has_terminal() abort
  return has('nvim') || has('terminal')
endfunction

function! nodecode#build_args(...) abort
  let l:extra = a:0 > 0 ? a:1 : []
  let l:cmd = [nodecode#bin()]

  let l:profile = s:opt('profile', '')
  if !empty(l:profile)
    call extend(l:cmd, ['-p', l:profile])
  endif

  let l:provider = s:opt('provider', '')
  if !empty(l:provider)
    call extend(l:cmd, ['--provider', l:provider])
  endif

  let l:model = s:opt('model', '')
  if !empty(l:model)
    call extend(l:cmd, ['--model', l:model])
  endif

  let l:effort = s:opt('effort', '')
  if !empty(l:effort)
    call extend(l:cmd, ['--effort', l:effort])
  endif

  let l:global_extra = s:opt('extra_args', [])
  if type(l:global_extra) == v:t_list && !empty(l:global_extra)
    call extend(l:cmd, l:global_extra)
  endif

  if type(l:extra) == v:t_list && !empty(l:extra)
    call extend(l:cmd, l:extra)
  endif

  return l:cmd
endfunction

function! nodecode#format_reference(filepath, has_range, line1, line2) abort
  if empty(a:filepath)
    return ''
  endif
  let l:rel = fnamemodify(a:filepath, ':~:.')
  let l:rel = substitute(l:rel, '\\', '/', 'g')
  if a:has_range > 0 && a:line1 > 0
    if a:line2 > a:line1
      return printf('@%s#L%d-L%d', l:rel, a:line1, a:line2)
    endif
    return printf('@%s#L%d', l:rel, a:line1)
  endif
  return '@' . l:rel
endfunction

function! nodecode#format_quickfix(items, prompt) abort
  let l:lines = []
  let l:max_items = s:opt('quickfix_max', 30)
  for l:item in a:items
    if len(l:lines) >= l:max_items
      break
    endif
    let l:text = trim(get(l:item, 'text', ''))
    if empty(l:text) && !get(l:item, 'valid', 0)
      continue
    endif
    let l:file = ''
    if get(l:item, 'bufnr', 0) > 0
      let l:file = bufname(l:item.bufnr)
    elseif !empty(get(l:item, 'filename', ''))
      let l:file = l:item.filename
    endif
    if !empty(l:file)
      let l:file = substitute(fnamemodify(l:file, ':~:.'), '\\', '/', 'g')
    else
      let l:file = '(unknown)'
    endif
    let l:lnum = get(l:item, 'lnum', 0)
    let l:col = get(l:item, 'col', 0)
    let l:type = toupper(get(l:item, 'type', ''))
    let l:loc = l:file
    if l:lnum > 0
      let l:loc .= ':' . l:lnum
      if l:col > 0
        let l:loc .= ':' . l:col
      endif
    endif
    if !empty(l:type)
      call add(l:lines, printf('- %s [%s] %s', l:loc, l:type, l:text))
    else
      call add(l:lines, printf('- %s %s', l:loc, l:text))
    endif
  endfor

  if empty(l:lines)
    return ''
  endif

  let l:header = empty(trim(a:prompt)) ? 'Fix these diagnostics:' : trim(a:prompt)
  return l:header . "\n" . join(l:lines, "\n")
endfunction

function! nodecode#is_loopback_url(url) abort
  let l:u = trim(a:url)
  return l:u =~# '^https\?://\(127\.0\.0\.1\|localhost\|\[::1\]\):[0-9]\+\(/\|#\|$\)'
endfunction

function! nodecode#parse_version(output) abort
  let l:lines = split(a:output, '\r\?\n')
  for l:line in l:lines
    let l:trimmed = trim(l:line)
    if !empty(l:trimmed)
      return l:trimmed
    endif
  endfor
  return ''
endfunction

function! nodecode#bufnr() abort
  return s:state.bufnr
endfunction

function! nodecode#is_running() abort
  let l:buf = s:state.bufnr
  if l:buf <= 0 || !bufexists(l:buf)
    return 0
  endif
  if has('nvim')
    let l:jid = s:state.job_id
    if l:jid <= 0
      return 0
    endif
    return jobwait([l:jid], 0)[0] == -1
  endif
  if !has('terminal')
    return 0
  endif
  return term_getstatus(l:buf) =~# 'running'
endfunction

function! s:configure_term_window() abort
  setlocal nonumber norelativenumber signcolumn=no nobuflisted bufhidden=hide
endfunction

function! s:open_split_cmd() abort
  let l:mode = s:opt('split', 'vertical')
  let l:size = s:opt('split_size', 0)
  if l:mode ==# 'tab'
    return 'tabnew'
  elseif l:mode ==# 'current'
    return 'enew'
  elseif l:mode ==# 'horizontal'
    return l:size > 0 ? printf('botright %dnew', l:size) : 'botright new'
  endif
  return l:size > 0 ? printf('botright vertical %dvnew', l:size) : 'botright vertical vnew'
endfunction

function! s:focus_buffer(buf) abort
  let l:win = bufwinnr(a:buf)
  if l:win != -1
    execute l:win . 'wincmd w'
    return 1
  endif
  let l:mode = s:opt('split', 'vertical')
  let l:size = s:opt('split_size', 0)
  if l:mode ==# 'tab'
    execute 'tab sbuffer ' . a:buf
  elseif l:mode ==# 'current'
    execute 'buffer ' . a:buf
  elseif l:mode ==# 'horizontal'
    if l:size > 0
      execute printf('botright %dsplit | buffer %d', l:size, a:buf)
    else
      execute printf('botright split | buffer %d', a:buf)
    endif
  else
    if l:size > 0
      execute printf('botright vertical %dvsplit | buffer %d', l:size, a:buf)
    else
      execute printf('botright vertical vsplit | buffer %d', a:buf)
    endif
  endif
  call s:configure_term_window()
  return 1
endfunction

function! s:start_terminal(cmd) abort
  if !nodecode#has_terminal()
    call s:warn('This Vim build lacks +terminal support. Use Vim 8.1+ (+terminal) or Neovim.')
    return -1
  endif
  let l:bin = nodecode#bin()
  if !executable(l:bin)
    call s:warn(printf('"%s" not found on PATH. Install from https://nodecode.ai/docs/install', l:bin))
    return -1
  endif

  if has('nvim')
    execute s:open_split_cmd()
    let l:buf = bufnr('%')
    let l:jid = termopen(a:cmd, {
          \ 'on_exit': function('s:on_nvim_exit'),
          \ })
    let s:state.bufnr = l:buf
    let s:state.job_id = l:jid
    call s:configure_term_window()
    startinsert
    return l:buf
  endif

  let l:mode = s:opt('split', 'vertical')
  let l:size = s:opt('split_size', 0)
  let l:opts = {
        \ 'term_name': 'nodecode',
        \ 'term_finish': 'close',
        \ }
  if l:mode ==# 'tab'
    tabnew
    let l:opts.curwin = 1
  elseif l:mode ==# 'current'
    let l:opts.curwin = 1
  elseif l:mode ==# 'horizontal'
    let l:opts.vertical = 0
    if l:size > 0
      let l:opts.term_rows = l:size
    endif
  else
    let l:opts.vertical = 1
    if l:size > 0
      let l:opts.term_cols = l:size
    endif
  endif

  let l:save_splitright = &splitright
  let l:save_splitbelow = &splitbelow
  set splitright splitbelow
  try
    let l:buf = term_start(a:cmd, l:opts)
  finally
    let &splitright = l:save_splitright
    let &splitbelow = l:save_splitbelow
  endtry

  let s:state.bufnr = l:buf
  let s:state.job_id = -1
  call s:configure_term_window()
  return l:buf
endfunction

function! s:on_nvim_exit(job_id, code, event) abort
  if s:state.job_id == a:job_id
    let s:state.job_id = -1
  endif
endfunction

function! nodecode#send_keys(text) abort
  if !nodecode#is_running()
    return 0
  endif
  if has('nvim')
    call chansend(s:state.job_id, a:text)
    return 1
  endif
  call term_sendkeys(s:state.bufnr, a:text)
  return 1
endfunction

function! nodecode#open(argstr, bang) abort
  let l:extra = empty(trim(a:argstr)) ? [] : split(a:argstr)
  if !a:bang && empty(l:extra) && nodecode#is_running()
    call s:focus_buffer(s:state.bufnr)
    if has('nvim')
      startinsert
    endif
    return s:state.bufnr
  endif
  let l:cmd = nodecode#build_args(l:extra)
  return s:start_terminal(l:cmd)
endfunction

function! nodecode#toggle() abort
  if nodecode#is_running()
    let l:win = bufwinnr(s:state.bufnr)
    if l:win != -1
      if winnr('$') > 1
        execute l:win . 'wincmd c'
      else
        execute l:win . 'wincmd w'
        enew
      endif
      return 0
    endif
    call s:focus_buffer(s:state.bufnr)
    if has('nvim')
      startinsert
    endif
    return s:state.bufnr
  endif
  return nodecode#open('', 0)
endfunction

function! nodecode#continue() abort
  return s:start_terminal(nodecode#build_args(['-c']))
endfunction

function! nodecode#resume(session_id) abort
  let l:extra = ['resume']
  if !empty(trim(a:session_id))
    call add(l:extra, trim(a:session_id))
  endif
  return s:start_terminal(nodecode#build_args(l:extra))
endfunction

function! nodecode#send(has_range, line1, line2, prompt) abort
  let l:filepath = expand('%:p')
  let l:ref = nodecode#format_reference(l:filepath, a:has_range, a:line1, a:line2)
  if empty(l:ref)
    call s:warn('Current buffer has no file path. Save the buffer first.')
    return 0
  endif

  let l:trimmed_prompt = trim(a:prompt)

  if nodecode#is_running()
    call s:focus_buffer(s:state.bufnr)
    if empty(l:trimmed_prompt)
      call nodecode#send_keys(l:ref . ' ')
    else
      call nodecode#send_keys(l:ref . ' ' . l:trimmed_prompt . "\r")
    endif
    if has('nvim')
      startinsert
    endif
    return 1
  endif

  let l:rel = substitute(fnamemodify(l:filepath, ':~:.'), '\\', '/', 'g')
  let l:extra = ['@' . l:rel]
  if a:has_range > 0 && a:line1 > 0
    let l:span = a:line2 > a:line1
          \ ? printf('Lines %d-%d of %s', a:line1, a:line2, l:rel)
          \ : printf('Line %d of %s', a:line1, l:rel)
    if empty(l:trimmed_prompt)
      call extend(l:extra, ['--', l:span])
    else
      call extend(l:extra, ['--', l:span . ': ' . l:trimmed_prompt])
    endif
  elseif !empty(l:trimmed_prompt)
    call extend(l:extra, ['--', l:trimmed_prompt])
  endif

  return s:start_terminal(nodecode#build_args(l:extra)) > 0
endfunction

function! nodecode#ask(has_range, line1, line2, prompt) abort
  let l:q = trim(a:prompt)
  if empty(l:q)
    call inputsave()
    let l:q = trim(input('Ask Nodecode: '))
    call inputrestore()
  endif
  if empty(l:q)
    return 0
  endif
  return nodecode#send(a:has_range, a:line1, a:line2, l:q)
endfunction

function! nodecode#quickfix(prompt) abort
  let l:items = getqflist()
  if empty(l:items)
    let l:items = getloclist(0)
  endif
  if empty(l:items)
    call s:warn('Quickfix and location lists are empty.')
    return 0
  endif

  let l:body = nodecode#format_quickfix(l:items, a:prompt)
  if empty(l:body)
    call s:warn('No valid diagnostics found in quickfix or location list.')
    return 0
  endif

  if nodecode#is_running()
    call s:focus_buffer(s:state.bufnr)
    call nodecode#send_keys(substitute(l:body, '\n', ' ', 'g') . "\r")
    if has('nvim')
      startinsert
    endif
    return 1
  endif

  let l:tmp = tempname() . '.txt'
  call writefile(split(l:body, '\n'), l:tmp)
  let l:cmd = nodecode#build_args(['--prompt-file', l:tmp])
  return s:start_terminal(l:cmd) > 0
endfunction

function! nodecode#web() abort
  let l:bin = nodecode#bin()
  if !executable(l:bin)
    call s:warn(printf('"%s" not found on PATH. Install from https://nodecode.ai/docs/install', l:bin))
    return ''
  endif
  let l:cmd = [l:bin]
  let l:profile = s:opt('profile', '')
  if !empty(l:profile)
    call extend(l:cmd, ['-p', l:profile])
  endif
  call extend(l:cmd, ['web', '--print'])
  let l:out = trim(system(s:cmd(l:cmd)))
  if v:shell_error != 0 || empty(l:out)
    call s:warn('Could not read local Web UI URL. Start Nodecode or enable the web cell in /cells.')
    return ''
  endif
  let l:url = split(l:out, '\r\?\n')[0]
  if !nodecode#is_loopback_url(l:url)
    call s:warn('Refused non-loopback Web UI URL.')
    return ''
  endif
  call s:info('Web UI ready: ' . substitute(l:url, '#.*$', '', ''))
  if executable('xdg-open')
    silent call system(s:cmd(['xdg-open', l:url]))
  elseif executable('open')
    silent call system(s:cmd(['open', l:url]))
  endif
  return l:url
endfunction

function! nodecode#check() abort
  let l:bin = nodecode#bin()
  let l:term_ok = nodecode#has_terminal()
  let l:exec_ok = executable(l:bin)
  if !l:exec_ok
    call s:warn(printf('CLI "%s" not found. Install: curl -fsSL https://nodecode.ai/install.sh | sh (see https://nodecode.ai/docs/install)', l:bin))
    return {'ok': 0, 'terminal': l:term_ok, 'executable': 0, 'version': ''}
  endif
  let l:out = system(s:cmd([l:bin, '--version']))
  let l:ver = nodecode#parse_version(l:out)
  if v:shell_error != 0 || empty(l:ver)
    call s:warn('CLI returned an error on --version.')
    return {'ok': 0, 'terminal': l:term_ok, 'executable': 1, 'version': ''}
  endif
  call s:info(printf('%s | terminal: %s | binary: %s', l:ver, l:term_ok ? 'ok' : 'missing', exepath(l:bin)))
  return {'ok': l:term_ok ? 1 : 0, 'terminal': l:term_ok, 'executable': 1, 'version': l:ver}
endfunction

function! nodecode#reset_state() abort
  let s:state.bufnr = -1
  let s:state.job_id = -1
endfunction

let &cpoptions = s:save_cpo
unlet s:save_cpo
