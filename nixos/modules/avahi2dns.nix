{ pkgs, lib, config, ... }:
let
	inherit (lib.options) mkOption mkEnableOption mkPackageOption;
	inherit (lib.modules) mkIf;
	t = lib.types;

	cfg = config.services.avahi2dns;
in
{
	# Interface.
	options = {
		services.avahi2dns.enable = mkEnableOption "avahi2dns";
		services.avahi2dns.package = mkPackageOption pkgs [ "qpkgs" "avahi2dns" ] { };
		services.avahi2dns.port = mkOption {
			type = t.port;
			description = lib.dedent ''
				The port to serve DNS on. 5353 is a commmon choice.
			'';
		};

		services.avahi2dns.timeout = mkOption {
			type = t.str;
			description = lib.dedent ''
				Timeout expression
			'';
			default = "2.5s";
		};

		services.avahi2dns.address = mkOption {
			type = t.str;
			description = lib.dedent ''
			'';
			default = "127.0.0.1";
		};

		services.avahi2dns.domains = mkOption {
			type = t.listOf t.str;
			description = lib.dedent ''
				List of search domains to resolve (`local`, `home`, etc).
			'';
			default = [ "local" ];
		};

		services.avahi2dns.debug = mkOption {
			type = t.bool;
			description = lib.dedent ''
				Enable debug logging. This logs a lot!
			'';
			default = false;
		};

		services.avahi2dns.v4 = mkOption {
			type = t.bool;
			description = lib.dedent ''
				Enable resolving to IPv4 addresses.
			'';
			default = true;
		};

		services.avahi2dns.v6 = mkOption {
			type = t.bool;
			description = lib.dedent ''
				Enable resolving to IPv6 addresses.
			'';
			default = false;
		};

		services.avahi2dns.finalArgs = mkOption {
			type = t.listOf t.str;
			internal = true;
			description = lib.dedent ''
				Use this to override the final argument list to `avahi2dns`, if you must.
			'';
		};

		services.avahi2dns.enableResolvedDelegate = mkOption {
			type = t.bool;
			default = false;
			description = lib.dedent ''
				Automatically create a `systemd.dns-delegate(5)`, to make systemd-resolved use Avahi for
				`config.services.avahi2dns.domains`.
			'';
		};
	};

	# Implementation.
	config = mkIf cfg.enable {

		# Priority 90 is stronger than the default priority (100), but lower than mkForce (50).
		services.avahi2dns.finalArgs = lib.mkOverride 90 ([
			"--addr=${cfg.address}"
			"--port=${toString cfg.port}"
			"--timeout=${cfg.timeout}"
		] ++ lib.optionals (!cfg.v6) [
			"--v4only"
		] ++ lib.optionals (!cfg.v4) [
			"--v6only"
		] ++ lib.optionals cfg.debug [
			"--debug"
		] ++ lib.concatMap (domain: [ "-d" domain ]) cfg.domains);

		# TODO: make the user configurable, like many Nixpkgs modules do.
		users.users.avahi2dns = {
			isSystemUser = true;
			createHome = false;
			group = "avahi2dns";
			extraGroups = [ "avahi" ];
		};

		users.groups.avahi2dns = { };

		systemd.services.avahi2dns = {
			wantedBy = [ "network.target" ];
			after = [ "avahi-daemon.service" ];
			serviceConfig = {
				ExecStart = lib.escapeShellArgs ([ (lib.getExe cfg.package) ] ++ cfg.finalArgs);
				ProtectSystem = "full";
				ReadWritePaths = [ "/run" "/var" ];
				ReadOnlyPaths = [ "/nix" ];
				PrivateDevices = true;
				NoNewPrivileges = true;
				User = "avahi2dns";
			};
		};

		services.resolved.dnsDelegates = mkIf cfg.enableResolvedDelegate {
			"avahi".Delegate = {
				DNS = "${cfg.address}:${toString cfg.port}";
				Domains = cfg.domains
				|> lib.map (domain: "~${domain}");
			};
		};

		environment.systemPackages = [ cfg.package ];

		warnings = let
			avahi2dnsButNotAvahi = mkIf (!config.services.avahi.enable) <| lib.dedent ''
				`services.avahi2dns` is enabled but `services.avahi` is not.
				This will probably not work.
			'';
			v4OnlyAndV6Only = mkIf (!cfg.v4 && !cfg.v6) <| lib.dedent ''
				`services.avahi2dns.v4` and `services.avahi2dns.v6` are both disabled.
				This will probably not work.
			'';
		in [
			avahi2dnsButNotAvahi
			v4OnlyAndV6Only
		];
	};
}

