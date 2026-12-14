if not $XONSH_INTERACTIVE:
	$XONSH_RAISE_SUBPROC_ERROR = True
	$XONSH_SUBPROC_CMD_RAISE_ERROR = True

try:
	# Nixpkgs likes to set this for purity, but I want Xonsh to be able to use
	# --user packages.
	del $PYTHONNOUSERSITE
except KeyError:
	pass

import builtins, operator, typing
import os, sys, io, errno, ctypes
import struct, re, shlex, shutil, textwrap, functools
from datetime import datetime, timedelta
import zoneinfo
from zoneinfo import ZoneInfo
import pathlib
from pathlib import Path

import xonsh as xonshmod
from xonsh.commands_cache import predict_true
from xonsh.events import events
from xonsh.procs.specs import SpecAttrDecoratorAlias
from xonsh.tools import unthreadable

# Add xonsh/rc.d and friends to sys.path, so we can import them interactively.
sys.path[0:0] = $XONSHRC_DIR[:]

# These variables are set to lambdas, and are not exported to subprocesses
# unless they have been evaluated at least once, it seems.
$HOSTNAME
$HOSTTYPE

#if p'/run/current-system/sw/bin/bash'.exists():
#	$XONSH_BASH_PATH_OVERRIDE = '/run/current-system/sw/bin/bash'

#
# Xonsh special environment variables.
#

def exit_code():
	try:
		return str(__xonsh__.lastcmd.pipecode)
	except (AttributeError, NameError):
		return '0'

def exit_color():
	try:
		return '{RED}' if __xonsh__.lastcmd.rtn != 0 else '{GREEN}'
	except (AttributeError, NameError):
		return '{GREEN}'

def shlvl_diff():
	# The SHLVL above baseline.
	# Without tmux, the baseline is 1. In tmux, the baseline is 2.
	if "TMUX" in ${...}:
		return str(int($SHLVL) - 2)
	return str(int($SHLVL) - 1)

if "TMUX" in os.environ:
	# We mark this as "zero width" with Prompt Toolkit's escapes for that.
	# https://python-prompt-toolkit.readthedocs.io/en/3.0.52/pages/reference.html#prompt_toolkit.formatted_text.ANSI
	# "Start of heading"
	SOH = "\x01"
	# "Start of text"
	STX = "\x02"
	def _prompt_escape():
		return f"{SOH}\x1b]133;A\x1b\\{STX}"
else:
	def _prompt_escape():
		return ""

def _jobs():
	num_jobs = len(__xonsh__.all_jobs)
	if not num_jobs:
		return ""
	if num_jobs == 1:
		return f"| (1 job)"
	return f"| ({num_jobs} jobs)"

$ENABLE_ASYNC_PROMPT = True
$PROMPT_FIELDS['exit_code'] = exit_code
$PROMPT_FIELDS['exit_color'] = exit_color
$PROMPT_FIELDS['shlvl'] = shlvl_diff
$PROMPT_FIELDS['prompt_escape'] = _prompt_escape
$PROMPT_FIELDS['jobs'] = _jobs
$TITLE = 'xonsh:{cwd} | {exit_code} | SL {shlvl}{jobs}'
$PROMPT = '{env_name}{GREEN}{user}@{hostname} {PURPLE}{cwd}{INTENSE_CYAN}{curr_branch: ({})}{exit_color} {prompt_end}{RESET} {prompt_escape}'
$CASE_SENSITIVE_COMPLETIONS = False
$DYNAMIC_CWD_ELISION_CHAR = "…"
$DYNAMIC_CWD_WIDTH = "40%"
#$MOUSE_SUPPORT = True
$XONSH_AUTOPAIR = False
$AUTO_PUSHD = True
$COMMANDS_CACHE_SIZE_WARNING = 8000
$CMD_COMPLETIONS_SHOW_DESC = True # Show path to binary in description of command completions.
$XONSH_HISTORY_BACKEND = 'sqlite'
$XONSH_HISTORY_SIZE = (2 ** 32, "commands")
# For things like LD_LIBRARY_PATH when using ctypes.
$UPDATE_OS_ENVIRON = True

# Oh my gods what you can do this??
# This makes `:::foo<TAB>` show a list of Unicode symbols matching "foo".
$XONSH_COMPLETER_SYMBOLS_PREFIX = ':::'
# And same for emoji.
$XONSH_COMPLETER_EMOJI_PREFIX = '::'


xontrib load -s abbrevs
if 'abbrevs' not in globals():
	maybe_abbrevs = aliases
else:
	maybe_abbrevs = abbrevs

aliases['ni-ignore'] = ['rg', '-v', r'(-usr)|(-env)|(-fhs)|(-extracted)']
aliases['nej'] = ['nix-eval-jobs', '--log-format', 'bar-with-logs', '--option', 'allow-import-from-derivation', 'false', '--verbose']

@aliases.register
@aliases.return_command
def _pcopy(args: list) -> list:
	try:
		args[0] = Path(args[0]).absolute().as_uri()
	except IndexError:
		pass
	return ['wl-copy', '-t', 'text/uri-list', *args]

def _penv(args):
	cat f'/proc/{args[0]}/environ' | tr '\0' '\n'

aliases['penv'] = _penv

# Use Neovim for everything.
$EDITOR = $(which nvim)
$VISUAL = $EDITOR
$SYSTEMD_EDITOR = $EDITOR
$NETCTL_EDITOR = $EDITOR

# Open nvim in read-only mode, pretending that the specified file is not actually a file
aliases['nvimscratch'] = 'nvim -R "+setlocal buftype=nofile bufhidden=hide noswapfile"'
aliases['rnvim'] = 'nvim -R'

@aliases.register
@aliases.return_command
def _msn(args: list):
	try:
		if args[0] in ('setup', 'configure'):
			return ['meson', *args]
	except IndexError:
		return ['meson', *args]

	return ['meson', args[0], '-C', 'build', *args[1:]]

# Make stuff follow XDG.
if sys.platform != 'darwin':
	#$XDG_RUNTIME_DIR = "/run/user/" + $(id -u).strip()
	$XDG_RUNTIME_DIR = f"/run/user/{os.getuid()}"

if "XDG_RUNTIME_DIR" in ${...}:
	$TMUX_TMPDIR = $XDG_RUNTIME_DIR

$CARGO_HOME = $XDG_DATA_HOME + '/cargo'
$LESSHISTFILE = $XDG_CACHE_HOME + '/less/history'
$LESSKEY = $XDG_CONFIG_HOME + '/less/lesskey'
aliases['tmux'] = 'tmux -u'

$PAGER = $(which moor).strip()
$DELTA_PAGER = 'moor --no-clear-on-exit --quit-if-one-screen --tab-size=4 --no-statusbar'
$NIX_PAGER = 'less'
$MANPAGER = 'moor'
$SYSTEMD_PAGER = 'moor --quit-if-one-screen --no-clear-on-exit'
$SYSTEMD_PAGERSECURE = 0
# Do not justify.
$MANOPT = '--nj'

def Pipe__repr__(self):
	return str(self())

if 'Pipe' in globals():
	Pipe.__repr__ = Pipe__repr__

aliases['tolist'] = 'Pipe(list)'

# Coreutils.
aliases['ls'] = 'eza -l --header --group --group-directories-first --classify --binary'
# You know. For mODified.
aliases['lsod'] = 'eza -l --header --group --group-directories-first --classify --binary --sort=modified'
aliases['lsg'] = 'eza -l --header --group --group-directories-first --classify --binary --git --git-ignore'
aliases['la'] = 'eza -l --header --group --group-directories-first --classify --binary --all --all'
aliases['lsd'] = 'eza -l --header --group --group-directories-first --classify --binary --all --all --treat-dirs-as-files --extended --mounts --icons=always'
aliases['lst'] = 'eza -l --header --group --group-directories-first --classify --binary --tree --ignore-glob=__pycache__ --ignore-glob=po --ignore-glob=locale'
aliases['cp'] = 'cp -vi'
aliases['mv'] = 'mv -vi'
aliases['rm'] = 'rm -vI'
aliases['ln'] = 'ln -vi'
aliases['mkdir'] = 'mkdir -vp'
aliases['chmod'] = 'chmod -v --preserve-root'
aliases['chown'] = 'chown -v --preserve-root'
aliases['chgrp'] = 'chgrp -v --preserve-root'
aliases['grep'] = 'grep --color=auto'
aliases['egrep'] = 'egrep --color=auto'
aliases['sed'] = 'sed -E'
aliases['less'] = 'less -R'
# `dict` is a Python keyword, lol
aliases['dct'] = 'dict'
if shutil.which("trash-put"):
	aliases['tp'] = 'trash-put'
else:
	aliases['tp'] = 'trash put'
aliases['lsof'] = 'grc lsof +c0'

# Coreutils-alike
aliases['rip'] = 'rip --seance'

def _rmlink(args: list):
	""" Like `unlink(1)`, but allows multiple arguments. """
	echo @(args) | xargs -n1 echo-exec unlink
aliases['rmlink'] = _rmlink

# Edit config shortcuts.
#edit = lambda path : $EDITOR + ' ' + str(path)
def edit(path):
	return [$EDITOR, Path(path).as_posix()]
# "Edit tmux"
aliases['et'] = [$EDITOR, p"~/.config/tmux/tmux.conf".as_posix()]
# "Edit vim"
aliases['ev'] = f"$EDITOR -S ~/.config/Session-nvim.vim"
# "Edit alacritty"
aliases['ea'] = edit(p'~/.config/alacritty/alacritty.yml')
# "Edit xonsh"
aliases['ex'] = edit($XDG_CONFIG_HOME + '/xonsh/rc.xsh')
# "Edit wezterm"
aliases['ew'] = [$EDITOR, "-O", p"~/.config/wezterm/wezterm.lua", p"~/.config/wezterm/utils.lua"]
# "Source xonsh"
aliases['sx'] = 'source ~/.config/xonsh/rc.xsh'
# "Edit Nix"
aliases['en'] = f"$EDITOR -S ~/.config/Session-nix.vim"

aliases['yt-dlp'] = 'yt-dlp --compat-options filename,format-spec,multistreams'

aliases['lg'] = 'lazygit'

# Utilities that I want to modify their default arguments, but also colorize if available.
maybe_colorize = { }
maybe_colorize['lspci'] = 'lspci'
maybe_colorize['lsdsk'] = 'lsblk -o NAME,FSTYPE,LABEL,TYPE,MOUNTPOINT,SIZE'
#aliases['lsd'] = 'lsblk -o NAME,FSTYPE,SIZE,MOUNTPOINT,LABEL,PARTLABEL,PARTTYPE'


# Color output. Note: aliases recursive into aliases other than themselves.
#if shutil.which('grc'):
#
#	# Forced color grc.
#	grcc = 'grc --colour=on'
#	aliases['grcc'] = grcc
#
#	commands = \
#		['df', 'free', 'ip', 'mount', 'netstat', 'ping', 'as', 'last', 'lsusb', 'netstat', 'ifconfig']
#
#	for command in commands:
#		aliases[command] = 'grc ' + command
#
#		forced = command + 'c' # Force color, even when piping.
#		aliases[forced] = f"{grcc} {command}"
#
#	for command, alias in maybe_colorize.items():
#		aliases[command] = f'grc {alias}'
#
#		forced = command + 'c' # Force color, even when piping.
#		aliases[forced] = f"{grcc} {alias}"
#
#	del commands, command, forced
#
#else:
#	aliases.update(maybe_colorize)

del maybe_colorize

if sys.platform == 'darwin':
	#aliases['df'] = 'grc --colour=on df -Ph | rg -v "/System/Volumes.+?/(VM|Preboot|Update)"'
	aliases['df'] = 'grc df -Ph'
	aliases['brewfd'] = 'fd --no-ignore-vcs -L'


# Forced normal terminal output for things besides grc, even when piping.
aliases['grepc'] = 'grep --color=always'
aliases['egrepc'] = 'egrep --color=always'
aliases['jqc'] = 'jq --color-output'
aliases['watchc'] = 'watch --color'
aliases['rgc'] = 'rg --smart-case --color=always --heading --line-number' # --smart-case is in the normal alias.
aliases['fdc'] = 'fd --color=always'

# rg and fd no ignore
# use -g and --glob for globbing (! negates).
aliases['rg'] = 'rg --smart-case'
aliases['rgi'] = 'rg --smart-case --no-ignore'
aliases['rgih'] = 'rg --smart-case --no-ignore --hidden'
aliases['rgl'] = 'rg --smart-case --follow'
aliases['rgli'] = 'rg --smart-case --follow --no-ignore'
aliases['rglih'] = 'rg --smart-case --follow --no-ignore --hidden'
# use -E, --exclude for globbing
aliases['fdi'] = 'fd --no-ignore'

# Miscellaneous.
aliases['wgetc'] = 'wget --content-disposition' # Uses server filename across redirects.
#aliases['curlc'] = 'curl --remote-name --remote-header-name --location --fail-with-body --xattr --write-out "%{stderr}\n%{filename_effective}\n"'
aliases['curlc'] = 'curl --remote-name --remote-header-name --location --fail-with-body --xattr'
# Other useful: `-I`/`--head`
aliases['curlv'] = 'curl --fail-with-body --location --show-headers'
aliases['xh'] = 'xh --all --verbose --check-status'
aliases['xhs'] = 'xhs --all --verbose --check-status'
aliases['xdgo'] = 'xdg-open'
aliases['mime'] = 'xdg-mime'
aliases['ffmpeg'] = 'ffmpeg -hide_banner'
aliases['ffprobe'] = 'ffprobe -hide_banner'
aliases['ffjson'] = 'ffprobe -hide_banner -v quiet -print_format json -show_format -show_streams'
aliases['exifjson'] = 'exiftool -json -g -struct -b'
aliases['mpv'] = 'mpv --osd-fractions'
aliases['diskus'] = 'diskus --size-format binary'
aliases['duf'] = 'duf -hide special'
aliases['prp'] = 'realpath .' # "Print real path".
aliases['tn'] = r"tr -d '\n'"
# XXX
#aliases['remake'] = 'mkdir $PWD ; cd $PWD'
aliases['rsync'] = 'rsync --recursive -hhh --links -v --info=progress2'
aliases['lsync'] = 'systemd-inhibit --mode=block --what=shutdown:sleep:idle --who=qyriad --why=rsync --no-pager --no-legend rsync --whole-file --recursive -hhh --links -v --info=PROGRESS2'
aliases['lsyncn'] = '/usr/bin/rsync -rvhhh --links --checksum --whole-file --info=progress2'
aliases['rclone'] = 'rclone -P'
aliases['pgrep'] = 'pgrep -i'
aliases['ppid'] = 'ps -o ppid= -p' # Get parent pid of process specified by pid.
aliases['ptree'] = 'pstree --long --show-pids --show-parents --color=age'
maybe_abbrevs['userctl'] = 'systemctl --user'
aliases['diaryctl'] = 'journalctl --user'
aliases["busctl"] = ["busctl", "--full", "--verbose"]
aliases['ins'] = 'insect'
aliases['siliconx'] = 'silicon --no-window-controls --pad-horiz=20 --pad-vert=20'
aliases['silicon-slide'] = 'silicon --no-window-controls --pad-horiz=0 --pad-vert=0 --no-round-corner --no-line-number'
aliases["moaro"] = [$PAGER, "-quit-if-one-screen"]
aliases['jg'] = 'jj'
aliases['jgn'] = 'jj --ignore-working-copy --no-pager'
aliases['jl'] = 'jj l'
aliases['jlo'] = 'jj lo'
aliases['js'] = 'jj s'
aliases['jsp'] = 'jj split -i'
aliases['hyfetch'] = 'env SHELL=xonsh hyfetch'
aliases['dedent'] = lambda args, stdin: textwrap.dedent(stdin.read())
aliases['striptext'] = lambda args, stdin: stdin.read().strip()
aliases['tcopy'] = 'tmux load-buffer -w -'
aliases['tpaste'] = 'tmux save-buffer -'
aliases['nopager'] = 'env PAGER=cat MANPAGER=cat GIT_PAGER=cat NIX_PAGER=cat SYSTEMD_PAGER=cat DELTA_PAGER=cat'
aliases['nosleep'] = 'systemd-inhibit --what=sleep'
aliases['nd'] = 'niz develop'
aliases['nixos-rebuild'] = 'nixos-rebuild --sudo --no-reexec'
@aliases.register
@aliases.return_command
def _nix_tmp(args: list):
	pkg, *rest = args
	return [
		'niz',
		'build',
		'-o', f'/tmp/result-{pkg}',
		'-f', '<nixpkgs>',
		'--arg', 'config', '{ allowUnfree = true; microsoftVisualStudioLicenseAccepted = true; }',
		f'{pkg}^*',
	]
maybe_abbrevs['nds'] = 'niz develop -f ./shell.nix'
# strace --color=always --silence=attach,exit --signal=none -y -e read,write -s999
# strace handy arguments:
# -z / --successful-only
# -Z --failed-only
# --silence=attach,exit
# --signal=none
# -y / --decode-fds
# -Y / --decode-pids=comm (print command names for pids)
# -X verbose / --const-print-style=verbose (output named constants as numbers with name as a comment)
# -s 64 --string-limit=64
# --tips / --tips=id:random,format:compact
#aliases['stracey'] = ['strace', '-yyY', '-s', '128', '--silence=attach,exit', '--signal=none', '--tips=id:random,format:compact']
aliases['stracey'] = [
	'strace',
	'--decode-fds=all', # -yy
	'--decode-pids=comm', # -Y
	'--string-limit=128', # -s128
	'--silence=attach,exit',
	'--signal=none',
	'--tips=id:random,format:compact',
]
# trace=symlink,rename,creat,open,chmod,chown,chown32,copy_file_range,fchmod,fchmodat,fchown,fchown32,fchown32,fcntl,fcntl64,fsetxattr,ftruncate,ftruncate64,ioctl,lchown,lchown32,link,linkat,lsetxattr,mkdir,mkdirat,mknod,mknodat,rename,renameat,renameat2,removexattr,rmdir,setxattr,symlink,symlinkat,truncate,truncate64,unlink,unlinkat
aliases['strace-exec'] = ['strace', '--silent=attach,exit', '-s', '9999', '--signal=!all', '--successful-only', '--follow-forks', '--seccomp-bpf', '-e', 'execve']

# objdump handy arguments:
# -M intel
# --demangle
aliases['objdumpx'] = ['objdump', '--special-syms', '--disassembler-color=extended', '--visualize-jumps=extended-color']

aliases['timex'] = ["time", "-f", "Elapsed: %e seconds\nUser: %U\nSystem: %S\nMaxres: %M Kbytes"]

aliases['@lines'] = SpecAttrDecoratorAlias(dict(output_format="list_lines"), "Use list_lines output format")
aliases['@path'] = SpecAttrDecoratorAlias({
	"output_format": lambda lines: Path(":".join(lines)),
})


$YTDLP_YOUTUBE = '%(channel)s/%(upload_date>%Y-%m-%d,release_date>%Y-%m-%d)s - %(title)s [%(id)s].%(ext)s'
$YTDLP_TWITCH  = '%(uploader)s/%(upload_date>%Y-%m-%d,release_date>%Y-%m-%d)s - %(title)s [%(id)s].%(ext)s'

$FFMPEG_MUX_ONLY = shlex.split("-map_metadata 0 -map_chapters 0 -map 0 -c:v copy -c:a copy -c:s copy")

$CMAKE_DEFAULT = shlex.split("-DCMAKE_EXPORT_COMPILE_COMMANDS=ON -DCMAKE_BUILD_TYPE=RelWithDebInfo")
#$CMAKE_MULTI = shlex.split("-DCMAKE_EXPORT_COMPILE_COMMANDS=ON -DCMAKE_DEFAULT_BUILD_TYPE=RelWithDebInfo")

def _wine32(args):
	overrides = {
		'WINEPREFIX': f"$HOME/.wine32",
		'WINEARCH': 'win32',
	}

	with ${...}.swap(**overrides):
		wine @(args)

aliases['wine32'] = _wine32

def _mkcd(path):
	mkdir -vp @(path)
	cd @(path)

aliases['mkcd'] = _mkcd

def _appfd(pattern):
	fd @(pattern) /usr/share/applications ~/.local/share/applications

aliases['appfd'] = _appfd

def _apprg(pattern):
	rg @(pattern) /usr/share/applications ~/.local/share/applications

aliases['apprg'] = _apprg

def _tmuxman(what):
	man tmux | less rf"+/^\s+{what[0]}"

aliases['tmuxman'] = _tmuxman

def _copyfrom(hostname):
	ssh @(hostname) tmux show-buffer | wl-copy

aliases['copyfrom'] = _copyfrom

def _rm_transient(name):
	systemctl --user show @(name) -p FragmentPath | cut -d= -f2 | xargs rm -i

aliases['rm-transient'] = _rm_transient

@aliases.register
@aliases.return_command
def _reenv():
	return ["source-bash", "--aliascmd", "", $(tmux show-environment -s | rg -v unset)]

def _rekey():
	$SSH_AUTH_SOCK = $(gpgconf --list-dirs agent-ssh-socket).strip()
	gpg-connect-agent reloadagent /bye > /dev/null

aliases['rekey'] = _rekey

def _ftail(path):
	tail -f @(path) 2>&1 | perl -ne "if (/file truncated/) {system 'clear'} else {print}"

aliases['ftail'] = _ftail

def _delssh(linenum):
	sed -i @(linenum)d ~/.ssh/known_hosts

aliases['delssh'] = _delssh

def _proc_get(p, key):
	if key == "pid":
		return p.pid
	return getattr(p, key)()

def _procs(**kwargs):
	import psutil
	res = []
	for p in psutil.process_iter():
		for key, value in kwargs.items():
			if _proc_get(p, key) == value:
				res.append(p)

	return res

def _psearch(args: list):
	args = dict([arg.split("=") for arg in args])
	processes = _procs(**args)
	return "\n".join([str(p.pid) for p in processes])

aliases["psearch"] = _psearch

def _xonsh_dev_env(installable):
	from tempfile import NamedTemporaryFile
	with NamedTemporaryFile('w') as nixenv:
		# Capture the environment setup commands from Nix.
		envdata = $(nix print-dev-env @(installable))

		# Handle error when executing the Nix command.
		if not envdata:
			return

		# Can't trust Nix to do this...
		nixenv.write('set -e\n')

		# Write environment setup file. Must be a file or else Xonsh fails when executing imported bash functions.
		nixenv.write(envdata)

		# Flush to make sure it's ready by the time we source it
		nixenv.flush()

		# Using an RC file allows Xonsh to continue running with the sourced environment
		with NamedTemporaryFile('w') as xonshrc:

			xonshrc.write(f'source-bash {nixenv.name}\n')

			xonshrc.flush()

			# Start Xonsh using our environment then the Nix one, this prevents a few issues.
			# Yes the argument syntax for multiple RC files is cursed like this, lol.
			![xonsh --rc ~/.config/xonsh/rc.xsh @(xonshrc.name)]

aliases['nix-devenv'] = _xonsh_dev_env
aliases['nix-internal-to-json'] = [
	'sed',
	's/^@nix //',
]
aliases['nix-json-to-raw'] = [
	"jq",
	r'. | map(.fields[0]) | map(select(type == "string")) | join("\n")',
	'--raw-output',
	'--slurp',
]

aliases['drv-json'] = ['jq', '--from-file', '~/.config/xonsh/drv_json.jq']


aliases['hlas'] = 'bat --paging never --tabs=4 --style=plain -l'

def _gac(name):
	git cherry-pick -n @(name)
	git reset

aliases['gac'] = _gac


def _gitls(args):
	git ls-tree HEAD --name-only | xargs @$(which ls) -d @(args)

aliases['gitls'] = _gitls

def _gac(name):
	git cherry-pick -n @(name)
	git reset

aliases['gac'] = _gac

bashcomp = __xonsh__.completers['bash']

from xonsh.completers.tools import *
from xonsh.parsers.completion_context import CommandArg
@contextual_completer
def _gac_completer(context):

	if context.command and context.command.args and context.command.args[0].value == 'gac':

		if len(context.command.args) > 1:
			old_args = context.command.args[1:]
		else:
			old_args = ()

		new_args = (
			CommandArg(value='git'),
			CommandArg(value='cherry-pick'),
		) + old_args

		new_arg_index = context.command.arg_index + 1
		new_command = context.command._replace(args=new_args, arg_index=new_arg_index)
		new_context = context._replace(command=new_command, python=None)

		return bashcomp(new_context)

if 'gac_alias' in XSH.completers:
	completer remove gac_alias

completer add gac_alias _gac_completer

xontrib load qcompleters

def read_to_bytes(name):
	with open(name, 'rb') as f:
		data = f.read()
	return data


def read_to_string(name):
	with open(name, 'r') as f:
		s = f.read()
	return s


def addr(val):
	return '0x{:09_x}'.format(val)


def _ranger_cd(path=None):

	path = path if path else os.getcwd()

	temp = $(mktemp -t tmp.XXXXXX).strip()

	@($(which -s ranger).strip()) --choosedir=@(temp) @(path)

	# cd into the new directory, if any.
	if os.path.exists(temp):

		new_path = read_to_string(temp)

		if new_path and new_path != os.getcwd():
			cd @(new_path)

		os.remove(temp)


#aliases['ranger'] = _ranger_cd


def _detach_kernel_drivers(dev):
	for i in range(len(dev.configurations()[0].interfaces())):
		try:
			dev.detach_kernel_driver(i)
		except usb.core.USBError:
			pass

aliases['detach-kernel-drivers'] = _detach_kernel_drivers

envs_pattern = re.compile(r"\$(.+?)\b")
def envs(s: str):
	return [envs_pattern.sub(lambda varmatch: os.environ.get(varmatch.group(1), ""), s)]


@aliases.register
def _bak(args: list):
	for file in args:
		# Be a bit smart. If we were given something like `bak foo.txt.bak`,
		# and `foo.txt` exists but `foo.txt.bak` doesn't, then operate on `foo.txt` instead.
		# This is particularly helpful for things like pressing <Up> and changing an `unback`
		# command to a `bak` command without having to change the filename argument.
		if file.endswith(".bak"):
			double_bak = Path(f"{file}.bak")
			if not double_bak.exists():
				file = str(file).removesuffix(".bak")

		$[mv @(file) f"{file}.bak"]

@aliases.register
def _unbak(args: list):
	for file in args:
		# Be a bit smart. If we were given something like `unbak foo.txt`,
		# and `foo.txt` doesn't exist but `foo.txt.bak` does, then operate on `foo.txt.bak` instead.
		# This is particularly helpful for things like pressing <Up> and changing a `bak`
		# command to be an `unbak` command without having to change the filename argument.
		if not file.endswith(".bak"):
			with_bak = f"{file}.bak"
			if not Path(file).exists() and Path(with_bak).exists():
				file = with_bak

		$[mv @(file) f"{file.removesuffix('.bak')}"]

def _nix_create_dev_files(args: list):
	import platform
	nix_system = f"{platform.machine()}-{platform.system()}".lower()
	$[mkdir -p .nix]
	dev_envs = json.loads($(nix flake show --json | jq f'.devShells["{nix_system}"] | keys'))
	for dev_env in dev_envs:
		$[nix print-dev-env f".#{dev_env}" > f".nix/{dev_env}.sh"]

aliases["nix-create-dev-files"] = _nix_create_dev_files
aliases['nr'] = ['niz', 'repl']

@unthreadable
def _git_diff_merge(args: list):
	main = args[0]
	feature = args[1]
	merge_base = $(git merge-base @(feature) @(main)).strip()
	$[git diff f"{merge_base}..{feature}"]

aliases["git-diff-merge"] = _git_diff_merge

aliases['verynice'] = shlex.split('ionice -c 3 nice')
aliases['lspid'] = 'ps -A --no-headers -o pid'
#
# Datetime convenience functions and types.
#

def localnow():
	""" Because datetime.now() returns a timezone-less datetime for some reason. """
	return datetime.now().astimezone()

def localtz():
	return localnow().tzinfo

def utcnow():
	return datetime.now().astimezone(ZoneInfo('UTC'))

# Xontribs in our own dotfiles should be less silent.
xontrib load sudo_alias maybe_colorize capabilityprompt
# Uncomment when we determine performance impact.
#xontrib load zonehacks prelude

# xontrib-abbrevs, xonsh-direnv, xontrib-term-integrations, xontrib-broot
xontrib load -s abbrevs, direnv, term_integration, broot

if "abbrevs" in globals():
	abbrevs["|&"] = "2>&1 |"
	#abbrevs['procinfo'] = 'ps -wwc -o user,pid,ppid,ucomm,state,%mem=MEM%,%cpu=CPU%,args -p'
	abbrevs['procinfo'] = 'ps -wwc -o user,pid,ppid,ucomm,state,%mem=MEM%,%cpu=CPU%,nice,pgid,sess,args -p'
else:
	aliases['procinfo'] = 'ps -wwc -o user,pid,ppid,ucomm,state,%mem=MEM%,%cpu=CPU%,nice,pgid,sess,args -p'

#xontrib load output_search
#xontrib load whole_word_jumping
#xontrib load argcomplete

xontrib load prelude
