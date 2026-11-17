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
		services.avahi2dns.package = mkPackageOption pkgs [ "qpkgs" "avahi2dns" ];
		services.avahi2dns.port = mkOption {
			type = t.port;
			description = lib.dedent ''
				The port to serve DNS on. 5353 is a commmon choice.
			'';
		};
	};

	# Implementation.
	config = mkIf cfg.enable {
		systemd.services.avahi2dns = {
			wantedBy = [ "network.target" ];
			after = [ "avahi-daemon.service" ];
			serviceConfig.ExecStart = lib.concatStringsSep " " [
				(lib.getExe cfg.package)
				"--port=${toString cfg.port}"
			];
		};

		warnings = [
			{
				condition = !config.services.avahi.enable;
				message = lib.dedent ''
					`services.avahi2dns` is enabled but `services.avahi` is not.
					This probably will not work.
				'';
			}
		];
	};
}

