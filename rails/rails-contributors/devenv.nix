{ config, lib, pkgs, ... }:
{
  languages.ruby = {
    enable = true;
    versionFile = config.devenv.root + "/.ruby-version";
    lsp.enable = false;
    # Use the Bundler that ships with Ruby: it switches to the version in
    # Gemfile.lock's BUNDLED WITH, which nixpkgs' bundler neither does nor
    # matches (it rewrites the lockfile and resolves gems for an older one).
    bundler.enable = false;
  };

  # Native gems must not be reused after the Ruby package changes.
  env.BUNDLE_PATH = lib.mkForce (
    "${config.env.DEVENV_STATE}/.bundle/"
    + builtins.baseNameOf (toString config.languages.ruby.package)
  );

  # Capistrano and its SSH gems, only needed to deploy; rbnacl-libsodium
  # would compile libsodium.
  env.BUNDLE_WITHOUT = "deployment";

  packages = with pkgs; [
    cmake # rugged builds its bundled libgit2
    git
    libyaml
    openssl # libgit2's HTTPS backend
    pkg-config
    sqlite # bin/rails dbconsole; the sqlite3 gem ships its own library
    zlib
  ];

  tasks."rails-contributors:setup" = {
    exec = ''
      set -euo pipefail
      # The application reads the Rails history from this mirror, and its
      # initializer refuses to boot without it.
      if [[ ! -d rails.git ]]; then
        git clone --mirror https://github.com/rails/rails.git
      fi
      BUNDLE_FROZEN=true bundle install
      bin/rails db:prepare
    '';
  };

  # Runs the whole suite (seconds).
  tasks."rails-contributors:test" = {
    exec = ''
      set -euo pipefail
      bundle check >/dev/null || BUNDLE_FROZEN=true bundle install
      RAILS_ENV=test bin/rails db:prepare
      bin/rails test
    '';
  };
}
