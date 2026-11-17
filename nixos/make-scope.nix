{
	pkgs,
	lib,
	agenix,
	qyriad-nur ? throw "provide either qyriad-nur or qpkgs",
	qpkgs ? import qyriad-nur { inherit pkgs lib; },
	niz,
	log2compdb,
	pzl,
	cappy,
	git-point,
	systemd-proxy-notify,
	xil,
	xonsh-source,
	originfox-source,
	fx-autoconfig-source,
}: let

	agenix' = import agenix { inherit pkgs; };
	shellArray = name: "\${${name}[@]}";

in lib.makeScope qpkgs.newScope (self: {
	callInline = f: self.callPackage f { };

	# https://github.com/MrOtherGuy/fx-autoconfig
	fx-autoconfig = fx-autoconfig-source + "/program/config.js";

	# Currently unused. Would be nice to point Neovim at these.
	nvim-treesitter-parsers-all = pkgs.buildEnv {
		name = "nvim-treesitter-parsers-all";
		#extraPrefix = "/share/nvim/runtime";
		paths = pkgs.vimPlugins.nvim-treesitter-parsers
		|> lib.attrValues
		|> lib.filter lib.isDerivation;
	};

	# Just like `pkgs.runCommandLocal`, but without stdenv's default hooks,
	# which do things like check man pages and patch ELFs.
	runCommandMinimal = name: attrs: text: let
		userPreHook = if attrs ? preHook then
			attrs.preHook + "\n"
		else
			"";
		attrs' = attrs // {
			__structuredAttrs = true;
			strictDeps = true;
			preHook = userPreHook + ''
				defaultNativeBuildInputs=()
			'';
		};
	in pkgs.runCommandLocal name attrs' text;

	llvm-keg = self.callPackage ./pkgs/llvm-keg.nix { };

	gcc-keg = self.callInline ({
		lib,
		stdenv,
		runCommandMinimal,
		lndir,
	}: runCommandMinimal "gcc-keg" {
		nativeBuildInputs = [ lndir ];

		gcc = stdenv.cc;
		ld = stdenv.cc.bintools;
		libc = stdenv.cc.libc;

		outOpt = "${placeholder "out"}/opt/gcc";

		meta.description = "stdenv tools not in /bin";
	} <| lib.dedent ''
		mkdir -vp "$outOpt"
		lndir -silent "$gcc" "$outOpt"
		lndir -silent "$ld" "$outOpt"
		lndir -silent "$libc" "$outOpt"
	'');

	/** We've been running this command from our shell history for aaaages
	grcc /run/current-system/sw/bin/journalctl -efb0 | rg -v 'Trying to replace notification with id' --line-buffered | spacer --after 10 --stopwatch -w 90
	*/
	color-journal = self.callInline ({
		writeShellScriptBin,
		writeShellApplication
	}: writeShellApplication {
		name = "color-journal";

		derivationArgs = {
			__structuredAttrs = true;
			strictDeps = true;
		};

		text = lib.dedent ''
			set -euo pipefail
			export PATH="/run/current-system/sw/bin:$PATH"
			grc --colour=on \
				journalctl --pager-end --follow --boot=0 --no-tail --no-hostname \
				| rg --line-buffered -v 'Trying to replace notification with id' \
				| rg --line-buffered -v 'Failed to load module.+appmenu-gtk-module.+gtk_module_display_init' \
				| rg --line-buffered -v 'beeper(\x1b.+?m)?\[\d+\](\x1b.+?m)?: \[SDK\]' \
				| spacer --after 10 --stopwatch -w 90
		'';
		}
	);

	# PCloud's package is an *extracted* appimage, with vendored libraries
	# in `/lib` instead of linking against Nixpkgs libraries.
	# We don't want those in our own `/run/current-system/sw/lib`,
	# so we'll move the extracted appimage to `/opt`, and symlink the stuff
	# we care about (commands, .desktop files, icons) to `/`.
	pcloud-opt = self.callInline ({
		linkFarm,
		pcloud,
	}: linkFarm "${lib.getName pcloud}-opt-${lib.getVersion pcloud}" {
		"opt/pcloud" = pcloud;
		"bin" = "${placeholder "out"}/opt/pcloud/bin";
		"share" = "${placeholder "out"}/opt/pcloud/share";
	});

	# Systemd's upstream bash completions for systemctl don't include the (relatively new)
	# `--verbose` option.
	# It's annoying.
	# Let's just patch it in.
	systemctl-patched-bash-completions = self.callInline ({
		lib,
		runCommandMinimal,
		systemd,
	}: runCommandMinimal "systemctl-patched-bash-completions" {
		inherit systemd;
		completionPath = "share/bash-completion/completions";
		# Lower integer values are more prioritized.
		meta.priority = lib.meta.defaultPriority - 1;
	} <| lib.dedent ''
		install -Dm666 "$systemd/$completionPath/systemctl" ./systemctl
		substituteInPlace ./systemctl \
			--replace-fail "--version" "--version --verbose"
		install -Dm644 --target-directory="$out/$completionPath" ./systemctl
	'');

	steam-launcher-script = pkgs.writeShellScriptBin "launch-steam" ''
		export STEAM_FORCE_DESKTOPUI_SCALING=2.0
		export GDK_SCALE=2
		# Fix crackling audio in Rivals 2.
		export PULSE_LATENCY_MSEC=126
		export PIPEWIRE_LATENCY="2048/48000"

		exec /run/current-system/sw/bin/steam-run /lib/steam/bin_steam.sh "$@"
	'';

	inherit xonsh-source;
	xonsh = self.callPackage ./pkgs/xonsh { };

	originfox = self.callPackage (originfox-source + "/nix/package.nix") { };

	# An extremely cursed solution to our problem of Yuki waking up to a tty instead of
	# the lock screen until a key is pressed.
	unfuck-seat = ./pkgs/unfuck-seat.py
	|> (src: pkgs.replaceVars src {
		PYTHON = lib.getExe (pkgs.python3.withPackages (p: [ p.evdev ]));
	})
	|> (src: pkgs.writeScriptBin "unfuck-seat" (builtins.readFile src));

	inherit (agenix') agenix;

	obs-studio = pkgs.wrapOBS {
		plugins = [
			qpkgs.obs-chapter-marker-manager
		] ++ lib.attrValues {
			inherit (pkgs.obs-studio-plugins)
				input-overlay
				obs-pipewire-audio-capture
				obs-vkcapture
				obs-backgroundremoval
				obs-gstreamer
				obs-multi-rtmp
				# Nixpkgs update broke it.
				#obs-replay-source
				obs-source-record
			;
		};
	};

	nvtop-yuki = pkgs.nvtopPackages.full.override {
		amd = true;
		nvidia = true;
	};

	mpv = pkgs.mpv.override {
		scripts = with pkgs.mpvScripts; [
			mpv-webm
			uosc
		];
	};

	udev-rules = self.callPackage ./udev-rules { };
	udev-rules-i2c = self.callPackage ./udev-rules/i2c-package.nix { };

	nix-helpers = self.callPackage ./pkgs/nix-helpers.nix { };

	xil = let
		xil' = import xil { inherit pkgs; };
		withNixpkgsLix = xil'.override {
			inherit (pkgs.lixPackageSets.stable) lix;
		};
	in withNixpkgsLix.withConfig {
		callPackageString = lib.readFile ./xil-config.nix;
	};

	log2compdb = import log2compdb { inherit pkgs; };
	niz = import niz { inherit pkgs; };
	pzl = let
		pzl' = import pzl { inherit pkgs; };
	in pzl'.overridePythonAttrs {
		pythonRelaxDeps = [
			"psutil"
		];
	};
	cappy = import cappy { inherit pkgs qpkgs; };
	git-point = import git-point { inherit pkgs qpkgs; };
	systemd-proxy-notify = import systemd-proxy-notify { inherit pkgs qpkgs; };

	#armcord = pkgs.armcord.overrideAttrs (prev: {
	#	installPhase = ''
	#		runHook preInstall
	#		mkdir -p "$out/bin"
	#		cp -R "opt" "$out"
	#		cp -R "usr/share" "$out/share"
	#		chmod -R g-w "$out"
	#
	#		# Wrap the startup command
	#		makeWrapper $out/opt/ArmCord/armcord $out/bin/armcord \
	#			"''${gappsWrapperArgs[@]}" \
	#			--prefix XDG_DATA_DIRS : "${pkgs.gtk3}/share/gsettings-schemas/${pkgs.gtk3.name}/" \
	#			--add-flags "--ozone-platform=wayland --enable-features=WebRTCPipeWireCapturer" \
	#			--prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath prev.buildInputs}" \
	#			--suffix PATH : ${lib.makeBinPath [ pkgs.xdg-utils ]}
	#
	#		# Fix desktop link
	#		substituteInPlace $out/share/applications/armcord.desktop \
	#			--replace /opt/ArmCord/ $out/bin/
	#
	#		runHook postInstall
	#	'';
	#});

	#unpackSource = self.callPackage ./unpack-source.nix { };
	#/** Convenience shortcut for `unpackSource { inherit (drv) src; }; */
	#unpackDrvSrc = drv: self.unpackSource { inherit (drv) src; };
	#unpackSource = { url, hash ? null, ... }: fetchTarball ({
	#	inherit url;
	#} // lib.optionalAttrs (hash != null) {
	#	sha256 = hash;
	#});
	#unpackDrvSrc = drv: self.unpackSource { inherit (drv.src) url; };

	glances = (pkgs.glances.override {
		python3Packages = pkgs.python3Packages.overrideScope (final: prev: {
			# Optional dependency that was marked as insecure.
			python-jose = null;
		});
	}).overrideAttrs (final: prev: {
		# It's trying to run some network tests and I don't feel like dealing with that rn.
		dontUsePytestCheck = true;
		propagatedBuildInputs = with pkgs.python3Packages; (prev.propagatedBuildInputs or [ ]) ++ [
			nvidia-ml-py
			pysmart
			zeroconf
		] ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
			batinfo
			wifi
		];
	});

	# Optimize Ghostty for x86-64-v4
	ghostty = pkgs.ghostty.overrideAttrs (prev: let
		inherit (pkgs.stdenv) hostPlatform;
		zig = pkgs.zig_0_13;

		newZigHook = zig.hook.overrideAttrs {
			zig_default_flags = "-Doptimize=ReleaseFast --color off"
			+ lib.optionalString hostPlatform.isx86 " -Dcpu=x86_64_v4";
		};

		hookName = lib.getName zig.hook;

		withoutZigHook = lib.filter (p: lib.getName p != hookName) prev.nativeBuildInputs;
	in {
		nativeBuildInputs = withoutZigHook ++ [
			newZigHook
		];
	});

	aegisub = pkgs.aegisub.overrideAttrs (prev: {
		# PR 61 + our own patches
		# FIXME: the patch broke with an update.
		# Check if it's even needed anymore.
		#patches = [ ./pkgs/aegisub-sync-karaoke-video.patch ];
	});

	xkeyboard_config-patched-inet = self.callPackage ./pkgs/xkb-config-patched-inet.nix { };

	qlib = let
		qlib = import ./qlib.nix { inherit lib; };
	in lib // qpkgs.lib // qlib;

	# The wrapped environment variables for kdePackages.khelpcenter are a bit... overkill,
	# and seem to result in duplicate entries all over the place.
	# Let's just make a version that assumes it's running under NixOS.
	nixos-khelpcenter = pkgs.kdePackages.khelpcenter.overrideAttrs (prev: {
		dontWrapQtApps = true;

		postFixup = ''
			wrapProgram "$out/bin/khelpcenter" \
				--set QT_PLUGIN_PATH '/run/current-system/sw/lib/qt-6/plugins' \
				--set NIXPKGS_QT6_QML_IMPORT_PATH '/run/current-system/sw/lib/qt-6/qml'
		'';
	});

	#wireplumber-patched = self.runCommandMinimal "wireplumber-patched" {
	#	pname = "wireplumber";
	#	inherit (pkgs.wireplumber)
	#		version
	#		#buildInputs
	#	;
	#
	#	outputs = [ "out" "dev" "doc" ];
	#
	#	#nativeBuildInputs = pkgs.wireplumber.nativeBuildInputs ++ [ pkgs.lndir ];
	#	inputDerivation = pkgs.wireplumber;
	#	nativeBuildInputs = [ pkgs.lndir ];
	#
	#	#src = pkgs.symlinkJoin {
	#	#	name = "wireplumber-outputs";
	#	#	paths = [
	#	#		pkgs.wireplumber.out
	#	#		pkgs.wireplumber.dev
	#	#		pkgs.wireplumber.doc
	#	#	];
	#	#};
	#	src = pkgs.linkFarm "wireplumber-outputs" {
	#		inherit (pkgs.wireplumber)
	#			out
	#			dev
	#			doc
	#		;
	#	};
	#} <| lib.dedent ''
	#	cp --reflink=auto -r "$src/out" "$out"
	#	cp --reflink=auto -r "$src/dev" "$dev"
	#	cp --reflink=auto -r "$src/doc" "$doc"
	#'';

	qmlls = pkgs.linkFarm "qmlls" {
		"bin/qmlls" = lib.getExe' pkgs.qt6.qtdeclarative "qmlls";
	};

	pulseaudio-pactl = pkgs.linkFarm "pulseaudio-pactl" {
		"bin" = (lib.getBin pkgs.pulseaudio) + "/bin";
		"share/bash-completion" = pkgs.pulseaudio + "/share/bash-completion";
		"share/zsh" = pkgs.pulseaudio + "/share/zsh";
		"share/man" = (lib.getMan pkgs.pulseaudio) + "/share/man";
	};

	# binutils without "toolchain" stuff like `ld`, `ar`, etc.
	binutils-nolink = self.runCommandMinimal "binutils-nolink" {
		pname = "binutils-wrapper-no-link";
		inherit (pkgs) binutils;
		outputs = [ "out" "man" "info" ];
		binutilsMan = lib.getMan pkgs.binutils;
		binutilsInfo = lib.getOutput "info" pkgs.binutils;
		passthru = pkgs.binutils
		# `passthru.out` wins against `out`, I guess.
		|> lib.removeAttrsCalled pkgs.binutils.outputs;
		commandNames = [
			"addr2line"
			"nm"
			"objdump"
			"readelf"
			"size"
			"strings"
		];
	} (lib.dedent ''
		for name in "${shellArray "commandNames"}"; do
			install -Dm a=rx "$binutils/bin/$name" --target-directory "$out/bin/"
		done

		cp --reflink=auto -r "$binutilsMan" "$man"
		cp --reflink=auto -r "$binutilsInfo" "$info"
	'');
})
