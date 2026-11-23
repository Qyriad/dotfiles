# This module assumes it is only included on Darwin!

{ lib, config, ... }:

let
	t = lib.types;

	namesToTry = [
		config.networking.localHostName
		config.networking.computerName
		config.networking.hostName
	];

	nonEmpty = s: s != "" && s != null;

	firstNonEmpty = lib.findFirst nonEmpty "unnamed" namesToTry;
in
{
	options = {
		# This option exists in NixOS but not in nix-darwin.
		system.name = lib.mkOption {
			type = t.str;
			default = firstNonEmpty;
		};

		passthru = lib.mkOption {
			visible = false;
			description = lib.dedent ''
				This attribute will be exported as a system attribute.
				You can put whatever you want here.
			'';
		};
	};
}
