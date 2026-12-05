{ config, lib, pkgs, ... }:
let
  # Each checkout (main or worktree) gets its own base ports, hashed from its
  # root into 20000-27999, below the kernel's ephemeral range. devenv up still
  # moves to the next free port on a clash, but a checkout whose services are
  # down then points at unused ports, not at another checkout's services.
  rootHash = builtins.substring 0 4 (builtins.hashString "sha256" config.devenv.root);
  basePort = 20000 + 4 * lib.mod (lib.fromHexString rootHash) 2000;
in
{
  languages.ruby = {
    enable = true;
    version = "4.0.10";
    lsp.enable = false;
  };

  # Native gems must not be reused after the Ruby package changes.
  env.BUNDLE_PATH = lib.mkForce (
    "${config.env.DEVENV_STATE}/.bundle/"
    + builtins.baseNameOf (toString config.languages.ruby.package)
  );

  # libxml-ruby does not read PKG_CONFIG_PATH.
  env."BUNDLE_BUILD__LIBXML___RUBY" =
    "--with-xml2-include=${pkgs.libxml2.dev}/include/libxml2"
    + " --with-xml2-lib=${pkgs.libxml2.out}/lib";

  languages.javascript = {
    enable = true;
    package = pkgs.nodejs_24;
    lsp.enable = false;
    yarn.enable = true;
  };

  packages = with pkgs; [
    ffmpeg
    imagemagick
    libpq
    libpq.pg_config
    libxml2
    libyaml
    mupdf
    pkg-config
    poppler-utils
    sqlite
    vips
  ];

  # ruby-vips opens libvips through ffi by soname (libvips.so.42). ffi
  # searches the dynamic loader path, not pkg-config.
  env.LD_LIBRARY_PATH = lib.makeLibraryPath [ pkgs.vips ];

  services.postgres = {
    enable = true;
    package = pkgs.postgresql_19;
  };

  services.mysql = {
    enable = true;
    package = pkgs.mysql84;
    settings.mysqld = {
      port = basePort;
      # The X Protocol's fixed port 33060 would clash; Rails does not use it.
      mysqlx = "OFF";
    };
  };

  env.MYSQL_HOST = "127.0.0.1";
  env.MYSQL_PORT = toString config.processes.mysql.ports.main.value;

  services.redis = {
    enable = true;
    port = basePort + 1;
  };
  env.REDIS_URL = "redis://127.0.0.1:${toString config.processes.redis.ports.main.value}/0";
  env.REDIS_URLS = "${config.env.REDIS_URL},redis://127.0.0.1:${toString config.processes.redis.ports.main.value}/1";

  services.memcached = {
    enable = true;
    port = basePort + 2;
    startArgs = [ "-m" "1024" ];
  };
  env.MEMCACHE_SERVERS = "127.0.0.1:${toString config.processes.memcached.ports.main.value}";

  tasks."rails:setup" = {
    after = [
      "devenv:processes:postgres@ready"
      "devenv:processes:mysql@ready"
    ];
    exec = ''
      set -euo pipefail
      pg_isready
      mysqladmin --user=root ping
      bundle install
      yarn install
      bundle exec rake activerecord:db:rebuild
    '';
  };
}
