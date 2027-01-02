{ config, lib, ... }:
{
  languages.ruby = {
    enable = true;
    # The newest Ruby, as Mailpiece is made to be fast under its YJIT and ZJIT.
    # CI covers the older ones.
    version = "4.1.0";
    lsp.enable = false;
    # Use the Bundler that ships with Ruby: nixpkgs' bundler (2.7.2) crashes on
    # Ruby 4.1.
    bundler.enable = false;
  };

  # Native gems must not be reused after the Ruby package changes.
  env.BUNDLE_PATH = lib.mkForce (
    "${config.env.DEVENV_STATE}/.bundle/"
    + builtins.baseNameOf (toString config.languages.ruby.package)
  );

  tasks."mailpiece:setup" = {
    exec = ''
      set -euo pipefail
      BUNDLE_FROZEN=true bundle install
    '';
  };
}
