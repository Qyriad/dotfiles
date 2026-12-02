{ options, config, pkgs, lib, ... }:

{
	imports = [
		./modules/tailscale-ext.nix
		./modules/passthru-misc.nix
		./modules/avahi2dns.nix
	];

	# Bootloader.
	boot.loader = {
		systemd-boot.enable = true;
		efi.canTouchEfiVariables = true;
		efi.efiSysMountPoint = "/boot/efi";
	};

	# We want sysrqs to work.
	#boot.kernelParams = [ "sysrq_always_enabled" ];
	boot.kernel.sysctl = {
		"kernel.sysrq" = "1";
	};

	# Yes mount /tmp as a tmpfs.
	boot.tmp.useTmpfs = true;

	nix.nrBuildUsers = 32;
	nix.settings = {
		experimental-features = [
			"cgroups"
		];

		use-cgroups = true;
		build-users-group = "nixbld";
	};

	services.smartd = {
		enable = true;
		autodetect = true;
	};

	systemd.settings.Manager = {
		# Make the systemd stop timeout more reasonable.
		DefaultTimeoutStopSec = 20;
		# This key isn't a thing apparently?
		#DefaultJobRunningStopSec = 20;
		DefaultDeviceTimeoutSec = 20;

		# I think these are default but I'm forcing the issue.
		DefaultMemoryAccounting = "yes";
		DefaultTasksAccounting = "yes";

		# "Reached target Remote File Systems." -> "Reached target remote-fs.target - Remote File Systems."
		# Much better.
		StatusUnitFormat = "combined";
	};

	systemd.user.settings.Manager = {
		StatusUnitFormat = "combined";
	};

	systemd.slices.system-builder.sliceConfig = config.resources.builderSliceConfig;
	systemd.user.slices.user-builder.sliceConfig = config.resources.builderSliceConfig;

	# Make Nix builds not OOM my machine please.
	systemd.services."nix-daemon@" = {
		path = [ config.services.openssh.package ];
		serviceConfig = {
			#OOMScoreAdjust = "950";
			Slice = "system-builder.slice";
			#MemoryPressureWatch = "on";
			#ManagedOOMMemoryPressure = "kill";
			#ManagedOOMMemoryPressureLimit = "85%";
			#inherit (config.resources.builderSliceConfig) MemoryHigh MemoryMax;
			#IOWeight = 20;
			#MemoryAccounting = true;
			#IOAccounting = true;
			## Make the nix-daemon not kill our computer, at all costs.
			#IOSchedulingClass = lib.mkForce "idle";
			#IOSchedulingPriority = lib.mkForce 7; # Lowest priority.

			PassEnvironment = "SSH_AUTH_SOCK";
		};
	};

	services.dbus.implementation = "dbus";

	# Update timezone based on our location.
	services.localtimed.enable = true;
	services.geoclue2.enable = true;

	services.resolved.enable = true;
	networking.networkmanager.enable = true;
	networking.networkmanager.dns = "systemd-resolved";
	# Automatically enabled by enabling NetworkManager.
	# I don't need it though.
	networking.modemmanager.enable = false;

	services.resolved.settings.Resolve = {
		#LLMNR = "no";
		MulticastDNS = "no";
		ResolveUnicastSingleLabel = "yes";
		Cache = "no-negative";
		CacheFromLocalhost = "yes";
		#StaleRetentionSec = "900";
	};

	## Firewall for mDNS.
	#networking.firewall = {
	#	allowedTCPPorts = [ 5353 5355 ];
	#	allowedUDPPorts = [ 5353 5355 ];
	#};

	services.avahi2dns = {
		enable = config.services.avahi.enable;
		package = pkgs.qpkgs.avahi2dns;
		port = 5354;
		address = "127.0.0.1";
		enableResolvedDelegate = true;
	};

	services.avahi = {
		enable = true;
		openFirewall = true;
		# We use avahi for mDNS, but proxy it through systemd-resolved,
		# instead of via nss hosts.
		nssmdns4 = false;
		nssmdns6 = false;
		settings = {
			server.disallow-other-stacks = true;
			publish = {
				disable-publishing = false;
				disable-user-service-publishing = false;
				publish-addresses = true;
				publish-workstation = true;
				publish-hinfo = true;
			};
			reflector.enable-reflector = false;
		};
	};

	services.tailscale = {
		enable = true;
		#useRoutingFeatures = "both";
		openFirewall = true;
	};
	systemd.services.tailscaled.serviceConfig = lib.mkIf config.services.tailscale.enable {
		# Tailscaled is a biiiit too logspamy, and it's pretty stable.
		# We'll shove its logs to /var/log instead of our system journal.
		StandardOutput = "file:/var/log/tailscaled.log";
	};

	services.xserver.xkb = {
		layout = "us";
		variant = "";
	};

	#boot.binfmt.emulatedSystems = [
	#	"aarch64-linux"
	#	#"armv6l-linux"
	#	#"armv7l-linux"
	#	#"i386-linux"
	#	#"i486-linux"
	#	#"i586-linux"
	#	#"i686-linux"
	#	#"mips-linux"
	#	#"mips64-linux"
	#	#"powerpc-linux"
	#	#"powerpc64-linux"
	#	#"riscv32-linux"
	#	#"riscv64-linux"
	#	#"sparc-linux"
	#];

	i18n.defaultLocale = "en_GB.UTF-8";
	i18n.extraLocales = [
		"nl_NL.UTF-8/UTF-8"
	];
	i18n.extraLocaleSettings = {
		LC_ADDRESS = "en_US.UTF-8";
		LC_IDENTIFICATION = "en_US.UTF-8";
		LC_MEASUREMENT = "en_CA.UTF-8";
		LC_MONETARY = "en_US.UTF-8";
		LC_MESSAGES = "en_US.UTF-8";
		LC_NAME = "en_US.UTF-8";
		LC_NUMERIC = "en_US.UTF-8";
		LC_PAPER = "en_US.UTF-8";
		LC_TELEPHONE = "en_US.UTF-8";
		LC_TIME = "en_GB.UTF-8";
	};

	# Some programs (Signal) use this variable for what spellcheck languages to offer.
	# We want most programs to remain in English (for now), though, so we put it higher
	# in the priority order.
	# However we also have to put "C" before "nl" as well, or programs that just use the
	# *default* locale for English (which is a lot) will ignore "en" and go straight to "nl".
	# *sighs*.
	environment.sessionVariables."LANGUAGES" = "en:C:nl:es";
	environment.variables."LANGUAGES" = "en:C:nl:es";

	# Add ~/.local/bin to system path.
	environment.localBinInPath = true;

	services.openssh.enable = true;

	# Our normal user.
	users.users.qyriad = {
		isNormalUser = true;
		description = "Qyriad";
		extraGroups = lib.mkMerge [
			[ "wheel" "networkmanager" "plugdev" "dialout" "video" "audio" "cdrom" "i2c" "input" "pipewire" ]
			(lib.mkIf (options ? age) [ "keys" ])
		];
		shell = pkgs.zsh;
	};
	users.groups = {
		plugdev = { };
		video = { };
		cdrom = { };
		netdev = { };
	};

	documentation = {
		# Include -dev manpages
		dev.enable = true;
		# Make apropos(1) work.
		man.cache = {
			enable = true;
			# ...but don't singlehandledly double my nixos-rebuild times please.
			generateAtRuntime = true;
		};
		nixos.includeAllModules = true;
	};

	programs.xonsh = {
		enable = true;
		package = pkgs.qyriad.xonsh;
	};

	environment.sessionVariables = {
		BASH_COMPLETIONS = "${config.programs.bash.completion.package}/share/bash-completion/bash_completion";
	};

	programs.zsh.enable = true;

	programs.neovim = {
		enable = true;
		defaultEditor = true;
		package = pkgs.neovim-unwrapped.overrideAttrs {
			separateDebugInfo = true;
		};
	};

	programs.git = {
		enable = true;
		lfs.enable = true;
	};

	programs.tmux = {
		enable = true;
		plugins = with pkgs.tmuxPlugins; [
			tmux-thumbs
		];
	};

	# Covered by nix-index, not that its integrations support our shell.
	programs.command-not-found.enable = false;

	programs.zoxide.enable = true;

	programs.yazi = {
		enable = true;
	};

	programs.usbtop.enable = true;

	services.keyd = {
		# TODO: configure
		enable = false;
	};

	services.udev.packages = [
		pkgs.qyriad.udev-rules
		pkgs.qyriad.udev-rules-i2c
	];

	# Let us use our yubikey with age.
	services.pcscd.enable = true;

	services.nixseparatedebuginfod2.enable = true;
	systemd.services.nixseparatedebuginfod2.serviceConfig = {
		PrivateTmp = lib.mkForce false;
	};
	systemd.services.cups.serviceConfig = {
		PrivateTmp = lib.mkForce false;
	};
	systemd.services.power-profiles-daemon.serviceConfig = {
		PrivateTmp = lib.mkForce false;
	};
	systemd.services.upower.serviceConfig = {
		PrivateTmp = lib.mkForce false;
	};
	systemd.services.nscd.serviceConfig = {
		PrivateTmp = lib.mkForce false;
	};
	systemd.services.geoclue.serviceConfig = {
		PrivateTmp = lib.mkForce false;
	};

	# Mentioned by `power-profiles-daemon.service` under `After=`.
	# We'll give it what it wants.
	systemd.targets."display-manager" = {
		partOf = [ "display-manager.service" ];
		bindsTo = [ "display-manager.service" ];
		after = [ "display-manager.service" ];
	};
	systemd.services."display-manager" = {
		upholds = [ "display-manager.target" ];
	};

	# Systemd is complaining that the modprobe@ instances can't find `modprobe`.
	# idk if this is a NixOS bug or what but it's easy to fix.
	systemd.services."modprobe@".serviceConfig.ExecSearchPath = lib.makeBinPath [
		pkgs.kmod
	];

	systemd.user.services.waydroid-session = lib.mkIf config.virtualisation.waydroid.enable {
		serviceConfig = {
			Type = "simple";
			ExecStart = "${lib.getExe pkgs.waydroid} session start";
			ExecStop = "${lib.getExe pkgs.waydroid} session stop";
		};
	};

	# We agree with sudo-rs's reasoning:
	# https://github.com/trifectatechfoundation/sudo-rs/commit/fb51e41919c25e3b178c4f994e668a5fc80136ee
	security.sudo.extraConfig = lib.dedent ''
		Defaults pwfeedback
	'';

	security.wrappers."dmesg" = {
		owner = "root";
		group = "users";
		source = lib.getExe' pkgs.util-linux "dmesg";
		capabilities = "cap_syslog+ep";
		permissions = "u+rx,g+rx,o+r";
	};

	security.wrappers."cyme" = {
		owner = "root";
		group = "wheel";
		source = lib.getExe pkgs.qpkgs.cyme;
		capabilities = "cap_dac_override+ep";
		permissions = "u+rx,g+rx,o+r";
	};

	# FIXME: NixOS no longer allows non-ELF security wrappers.
	#security.wrappers.glances = {
	#	owner = "root";
	#	group = "wheel";
	#	source = lib.getExe pkgs.glances;
	#	#capabilities = "cap_sys_resource=ep,cap_sys_nice=ep,cap_sys_ptrace=ep,cap_dac_override=ep,cap_sys_admin=ep";
	#	capabilities = [
	#		"cap_sys_resource"
	#		"cap_sys_nice"
	#		"cap_sys_ptrace"
	#		"cap_dac_override"
	#		"cap_sys_admin"
	#	]
	#	#|> lib.map (s: "${s}=ep")
	#	|> lib.concatStringsSep ","
	#	|> (s: "${s}=ep");
	#	permissions = "u+rx,g+rx,o+r";
	#};

	boot.kernelModules = lib.optionals config.package-groups.music-production.enable [
		"snd_virmidi"
	];

	# Other packages we want available on Linux systems.
	environment.systemPackages = with pkgs; [
		efibootmgr
		efivar
		usbutils
		pciutils
		(gdb.override { enableDebuginfod = true; })
		qpkgs.strace-process-tree
		zps
		kmon
		# Needs AppKit on macOS?
		heh
		sysstat
		lm_sensors
		psmisc
		# apksigner dependency fails to build on macOS
		#(diffoscope.overrideAttrs { enableBloat = false; }) # libguestfs is broken
		rpm
		qyriad.binutils-nolink
		lsof
		iotop
		difftastic
		strace
		qpkgs.intentrace
		ltrace
		bpftrace
		trace-cmd
		watchexec
		exfat
		udftools
		nfs-utils
		caligula
		trashy
		socat
		# Let us use our yubikey with age.
		age-plugin-yubikey
		yubikey-manager
		systeroid
		poke
		libtree
		lurk
		qyriad.cappy
		bluetui
		watchlog
		dysk
		xcp
		ttylog
		app2unit
		#systemd-wait # cannot import GLib, introspection typelib not found
		pipectl
		lndir
		appimage-run
		havn
		below
		rclone
		# Awesome command.
		try
		ego
		lazyjournal
		gping
		procs
		# Best "list ports"-like utility we've found so far.
		lls
		choose
		daemontools
		systemfd
		qyriad.systemd-proxy-notify
		qyriad.systemctl-patched-bash-completions
	] ++ lib.optionals config.services.pipewire.enable [
		alsa-utils
		alsa-lib
		pulsemixer
		qpkgs.wiremix
	] ++ lib.optionals config.services.smartd.enable [
		smartmontools
	] ++ lib.optionals config.hardware.openrazer.enable [
		razer-cli
		polychromatic
		razergenie
	] ++ lib.optionals config.services.ratbagd.enable [
		config.services.ratbagd.package
	] ++ lib.optionals config.services.acpid.enable [
		acpid
	] ++ lib.optionals config.hardware.bluetooth.enable [
		bluez-tools
	] ++ lib.concatLists [
		config.systemd.packages # I want system services to also be in /run/current-system please.
		config.services.udev.packages # Same for udev...
		config.fonts.packages # and fonts...
		config.console.packages # and including console fonts too...
		config.boot.extraModulePackages # and extra kernel modules.
	];


	# WIP for exploring NixOS's mire of PAM options.
	passthru.security.pam.enabledServices = config.security.pam.services
	|> lib.filterAttrs (_: { ... }@service: service.enable)
	|> lib.mapAttrs (_: { ... }@service: service
		|> lib.removeAttrsCalled [ "enableKwallet" ]
		|> lib.filterAttrs (_: serviceOption: (serviceOption.enable or serviceOption) != false)
	)
	;

	passthru.kernel-version = {
		latest = lib.getVersion pkgs.linuxPackages_latest.kernel;
		stable = lib.getVersion pkgs.linuxPackages.kernel;
		current = lib.getVersion config.boot.kernelPackages.kernel;
	};

	warnings = let
		cfg = config.passthru.kernel-version;
	in lib.mkIf ((cfg.current != cfg.latest) && (cfg.current != cfg.stable)) [
		"Pinned Linux kernel version (${cfg.current}) is outdated; stable: ${cfg.stable}, latest: ${cfg.latest}"
	];

	# passthru.security.pam.allModules = config.passthru.security.pam.enabledServices
	# |> lib.foldlAttrs (acc: name: {
	# 	# account, auth, password, session, etc
	# 	rules,
	# 	...,
	# }: let
	# 	modulesPerRule = rules
	# in acc ++ [ value ]
	# ) [ ]
	# ;
}
