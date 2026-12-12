{ config, lib, pkgs, ... }:
let
  # Each checkout (main or worktree) gets its own PostgreSQL port, hashed from
  # its root into 20000-27999, below the kernel's ephemeral range.
  rootHash = builtins.substring 0 4 (builtins.hashString "sha256" config.devenv.root);
  basePort = 20000 + 4 * lib.mod (lib.fromHexString rootHash) 2000;
in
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

  # uglifier and coffee-rails run through ExecJS.
  languages.javascript = {
    enable = true;
    package = pkgs.nodejs_24;
    lsp.enable = false;
  };

  packages = with pkgs; [
    cmake # rugged builds its bundled libgit2
    git
    libpq
    libpq.pg_config
    libyaml
    openssl # libgit2's HTTPS backend
    pkg-config
    zlib
  ];

  # Production runs PostgreSQL 16; CI matches it.
  services.postgres = {
    enable = true;
    package = pkgs.postgresql_16;
    listen_addresses = "127.0.0.1";
    port = basePort;
    # config/database.yml connects as postgres, like CI and Docker.
    initialScript = "CREATE ROLE postgres SUPERUSER LOGIN;";
  };

  # Overrides the host and user of config/database.yml; each environment
  # keeps its database name.
  env.DATABASE_URL =
    "postgres://postgres@127.0.0.1:${toString config.processes.postgres.ports.main.value}";

  tasks."rails-contributors:setup" = {
    after = [ "devenv:processes:postgres@ready" ];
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

  # Runs the whole suite (seconds) with PostgreSQL up only for the run.
  tasks."rails-contributors:test" = {
    after = [ "devenv:processes:postgres@ready" ];
    exec = ''
      set -euo pipefail
      bundle check >/dev/null || BUNDLE_FROZEN=true bundle install
      RAILS_ENV=test bin/rails db:prepare
      bin/rails test
    '';
  };
}
