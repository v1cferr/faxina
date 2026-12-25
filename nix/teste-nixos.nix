# Só aqui a limpeza do Nix roda em um sistema de verdade: a máquina virtual tem a própria loja, que some no fim.
faxina: {
  name = "faxina-nixos";

  nodes.maquina =
    { pkgs, ... }:
    {
      virtualisation = {
        memorySize = 2048;
        writableStore = true;
      };
      users.users.ana = {
        isNormalUser = true;
        uid = 1000;
      };
      environment.systemPackages = [
        faxina
        (pkgs.writeShellScriptBin "python3-faxina" ''exec ${pkgs.python3}/bin/python3 -B "$@"'')
        pkgs.xvfb-run
        pkgs.dbus
      ];
      fonts.packages = [ pkgs.dejavu_fonts ];
      security.polkit.enable = true;
      # A mesma biblioteca que o Faxina usa, para chamar a lógica sem abrir a janela.
      environment.etc."limpar.py".text = ''
        import os, sys, time
        sys.path.insert(0, "${faxina}/share/faxina")
        from faxina import fontes, nix, verificacao

        assert nix.base() and fontes.suportado() and nix.disponivel() and nix.versao() >= nix.MINIMA
        assert os.getuid() == 1000
        r = nix.retratar()
        solto, aberto, sistema, novo = (open(f"/tmp/{n}").read().strip() for n in ("solto", "aberto", "sistema", "projeto"))
        assert solto in r.podem_sair, "o que ninguém usa tem que aparecer"
        assert novo not in r.podem_sair and sistema not in r.podem_sair
        # O programa é de outra conta: daqui não dá para ver que está aberto. Quem sabe é o Nix.
        assert aberto in r.podem_sair and r.sem_acesso
        vistos = {solto: r.podem_sair[solto], aberto: r.podem_sair[aberto]}
        passos = []
        f = nix.limpar(vistos, ao_andar=lambda a, b: passos.append((a, b)))
        assert (f.sairam, f.ficaram, f.exato) == ([solto], [aberto], True), f
        assert f.livre >= 5 * 10**6 and passos == [(1, 1)], (f.livre, passos)
        assert not os.path.exists(solto) and os.path.exists(aberto) and os.path.exists(novo)
        muitos = {c: n for c, n in nix.retratar().podem_sair.items() if c.endswith("-muitos")}
        assert len(muitos) == 400, len(muitos)
        comecou = []
        f = nix.limpar(muitos, lambda: bool(comecou), lambda a, b: comecou.append(a))
        existem = {c for c in muitos if os.path.exists(c)}
        print("cancelada:", f.parou, "saíram", len(f.sairam), "ficaram", len(f.ficaram))
        assert f.parou and f.sairam and f.ficaram and existem == set(f.ficaram) and not nix.quais_sairam(existem), (len(existem), len(f.ficaram))
        v = nix.versoes()
        assert [(x.perfil, x.numero, x.situacao) for x in v] == [("Sistema", 1, ["Em uso agora"])], v
        assert not nix.falta_reiniciar()
        print("tudo certo")
      '';
    };

  testScript = ''
    maquina.wait_for_unit("multi-user.target")
    ana = "sudo -iu ana "
    maquina.succeed("readlink -f /run/current-system > /tmp/sistema")
    # O primeiro início da máquina virtual não cria um perfil: cria aqui, como a instalação faria.
    maquina.succeed("nix-env -p /nix/var/nix/profiles/system --set $(cat /tmp/sistema)")
    maquina.succeed("head -c 6000000 /dev/urandom > /tmp/a && nix-store --add /tmp/a > /tmp/solto")
    # Um programa do administrador, que a conta comum não enxerga, usando algo que nada mais segura.
    maquina.succeed("head -c 2000000 /dev/urandom > /tmp/b && nix-store --add /tmp/b > /tmp/aberto")
    maquina.succeed("systemd-run --unit=aberto --setenv=USA=$(cat /tmp/aberto) sleep 1000")
    maquina.succeed("head -c 1000 /dev/urandom > /tmp/p && nix-store --add /tmp/p > /tmp/projeto")
    maquina.succeed(ana + "nix-store --add-root /home/ana/result -r $(cat /tmp/projeto)")
    maquina.succeed("mkdir -p /tmp/modelo && touch /tmp/modelo/{1..150}; for i in $(seq 400); do mkdir -p /tmp/m/$i; cp -r /tmp/modelo /tmp/m/$i/muitos; echo $i > /tmp/m/$i/muitos/1; done; nix-store --add /tmp/m/*/muitos")
    maquina.succeed("chmod 644 /tmp/solto /tmp/aberto /tmp/sistema /tmp/projeto")

    with subtest("A limpeza tira só o que foi visto e ninguém usa"):
        print(maquina.succeed(ana + "python3-faxina /etc/limpar.py"))

    with subtest("Sem o serviço do Nix, explica em vez de quebrar"):
        maquina.succeed("systemctl stop nix-daemon.socket nix-daemon.service")
        saida = maquina.fail(ana + "python3-faxina -c 'import sys; sys.path.insert(0, \"${faxina}/share/faxina\"); from faxina import nix; nix.retratar()' 2>&1")
        assert "nix-daemon está ligado" in saida, saida
        maquina.succeed("systemctl start nix-daemon.socket")

    with subtest("Todas as telas abrem"):
        saida = maquina.succeed(ana + "env FAXINA_TELAS=/tmp/telas GDK_BACKEND=x11 GSK_RENDERER=cairo xvfb-run -s '-screen 0 1280x900x24' dbus-run-session -- faxina --autoteste 2>&1")
        print(saida)
        maquina.succeed("test -s /tmp/telas/nix.png")
        maquina.copy_from_machine("/tmp/telas")
  '';
}
