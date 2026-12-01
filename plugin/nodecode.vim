" nodecode.vim - Vim and Neovim integration for Nodecode
" Maintainer: Foresight Labs <hi@nodecode.ai>
" License:    MIT
" Homepage:   https://nodecode.ai/docs/install

if exists('g:loaded_nodecode')
  finish
endif
if !has('nvim') && v:version < 800
  finish
endif
let g:loaded_nodecode = 1

let s:save_cpo = &cpoptions
set cpoptions&vim

command! -bang -nargs=* Nodecode call nodecode#open(<q-args>, <bang>0)
command! -nargs=0 NodecodeToggle call nodecode#toggle()
command! -nargs=0 NodecodeContinue call nodecode#continue()
command! -nargs=? NodecodeResume call nodecode#resume(<q-args>)
command! -range=0 -nargs=* NodecodeSend call nodecode#send(<count>, <line1>, <line2>, <q-args>)
command! -range=0 -nargs=* NodecodeAsk call nodecode#ask(<count>, <line1>, <line2>, <q-args>)
command! -nargs=* NodecodeQuickfix call nodecode#quickfix(<q-args>)
command! -nargs=0 NodecodeWeb call nodecode#web()
command! -nargs=0 NodecodeCheck call nodecode#check()

nnoremap <silent> <Plug>(nodecode-toggle) :<C-u>NodecodeToggle<CR>
nnoremap <silent> <Plug>(nodecode-continue) :<C-u>NodecodeContinue<CR>
nnoremap <silent> <Plug>(nodecode-send) :<C-u>NodecodeSend<CR>
xnoremap <silent> <Plug>(nodecode-send) :NodecodeSend<CR>
nnoremap <silent> <Plug>(nodecode-ask) :<C-u>NodecodeAsk<CR>
xnoremap <silent> <Plug>(nodecode-ask) :NodecodeAsk<CR>
nnoremap <silent> <Plug>(nodecode-quickfix) :<C-u>NodecodeQuickfix<CR>

let &cpoptions = s:save_cpo
unlet s:save_cpo
