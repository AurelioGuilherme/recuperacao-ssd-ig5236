#!/usr/bin/env bash
# Baixa o projeto upstream (Egorich-print/netac-nv7000-recovery, licenca MIT) para vendor/.
# Nosso tools/guided_flash.py importa o netac_pipeline.py dele.
source "$(dirname "$0")/_common.sh"
URL="https://github.com/Egorich-print/netac-nv7000-recovery"
# Commit revisado: o codigo roda como root e grava firmware. So mude depois de ler o diff.
PIN="${NETAC_UPSTREAM_COMMIT:-7b2f464871f6c2443691114046c7689e5bba4e4d}"
if [ -d "$UPSTREAM/.git" ]; then
    aviso "$UPSTREAM ja existe. Nao vou atualizar (um 'git pull' pode mudar o comportamento)."
else
    git clone "$URL" "$UPSTREAM" || die "Falha no git clone."
    git -C "$UPSTREAM" checkout -q "$PIN" || die "Commit $PIN nao encontrado no upstream."
fi
COMMIT="$(git -C "$UPSTREAM" rev-parse HEAD)"
[ "$COMMIT" = "$PIN" ] || die "vendor/ esta no commit $COMMIT, nao no revisado $PIN. Apague $UPSTREAM e rode de novo."
echo "$COMMIT" > "$LOG_DIR/upstream-commit.txt"
ok "Upstream em $UPSTREAM (commit $COMMIT)."
info "Commit registrado em logs/upstream-commit.txt. Se um dia o upstream mudar e algo quebrar:"
info "  git -C vendor/netac-nv7000-recovery checkout $COMMIT"
[ -f "$UPSTREAM/tools/recovery/netac_pipeline.py" ] || die "netac_pipeline.py nao encontrado no upstream."
