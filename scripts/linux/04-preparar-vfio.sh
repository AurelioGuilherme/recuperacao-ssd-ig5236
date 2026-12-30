#!/usr/bin/env bash
# Tira o SSD do driver nvme do kernel e liga ao vfio-pci, mantendo o dispositivo em D0.
# O SSD DEIXA DE APARECER como /dev/nvmeX ate rodar desfazer-vfio.sh (ou reiniciar).
source "$(dirname "$0")/_common.sh"
detecta_dev
info "Dispositivo: $DEV (ID $ID) | ponte/porta: $PORT"
if [ "$ID" != "1dbe:5636" ]; then
    aviso "O ID e $ID. O ROM mode visto ate hoje e 1dbe:5636. Se for 1dbe:5236, o disco provavelmente JA esta com firmware completo."
    confirma "Continuar mesmo assim?" "CONTINUAR"
fi

# Seguranca: nunca mexer num disco montado ou que contenha o sistema
CTRL="$(ls "/sys/bus/pci/devices/$DEV/nvme" 2>/dev/null | head -1 || true)"
if [ -n "$CTRL" ]; then
    for blk in /dev/${CTRL}n*; do
        [ -b "$blk" ] || continue
        if lsblk -nr -o MOUNTPOINTS "$blk" | grep -q .; then
            die "$blk tem particoes MONTADAS. Este e o disco do sistema ou esta em uso. Abortando."
        fi
    done
fi
info "Nenhuma particao montada nesse dispositivo."

sudo modprobe vfio-pci || die "Nao consegui carregar vfio-pci."
sudo modprobe iommufd 2>/dev/null || true
libera_irq_insegura

# --- IOMMU group: TODOS os dispositivos do grupo precisam estar no vfio-pci (ou sem driver),
# senao o BIND_IOMMUFD do passo 05 falha com "PermissionError: [Errno 1] Operation not permitted".
grupo_iommu
info "IOMMU group $GRUPO"
SIBLOG="$LOG_DIR/vfio-irmaos.txt"
if [ "${#IRMAOS[@]}" -gt 0 ]; then
    aviso "O SSD divide o IOMMU group $GRUPO com outros dispositivos:"
    for s in "${IRMAOS[@]}"; do
        sd="$(basename "$(readlink "/sys/bus/pci/devices/$s/driver" 2>/dev/null)" 2>/dev/null || true)"
        echo "    $(lspci -nn -s "$s")  [driver: ${sd:-nenhum}]"
        # Seguranca: nunca soltar controlador que tenha disco montado (ex.: SATA/NVMe do sistema)
        for blk in $(ls -d /sys/bus/pci/devices/$s/*/host*/target*/*/block/* /sys/bus/pci/devices/$s/nvme/*/nvme*n* 2>/dev/null); do
            b="/dev/$(basename "$blk")"
            if lsblk -nr -o MOUNTPOINTS "$b" 2>/dev/null | grep -q .; then
                die "$s controla $b, que esta MONTADO (provavelmente o sistema). Nao da pra liberar esse grupo. Mude o SSD de slot M.2 (prefira o slot ligado a CPU) ou rode o Linux de um pendrive."
            fi
        done
    done
    aviso "Esses dispositivos vao PARAR de funcionar (ex.: USB, rede, audio) ate rodar desfazer-vfio.sh ou reiniciar."
    aviso "Se o teclado/mouse estiver em um controlador USB da lista, use teclado em outra porta ou SSH."
    aviso "Alternativa sem isso: mudar o SSD para outro slot M.2 que fique num grupo so dele."
    confirma "Ligar TODOS esses dispositivos ao vfio-pci?" "LIBERAR"
    : > "$SIBLOG"
    for s in "${IRMAOS[@]}"; do
        if [ -e "/sys/bus/pci/devices/$s/driver" ]; then
            sd="$(basename "$(readlink "/sys/bus/pci/devices/$s/driver")")"
            [ "$sd" = "vfio-pci" ] && continue
            echo "$s $sd" >> "$SIBLOG"
            echo "$s" | sudo tee "/sys/bus/pci/drivers/$sd/unbind" >/dev/null || die "unbind de $s falhou."
        else
            echo "$s -" >> "$SIBLOG"
        fi
        echo vfio-pci | sudo tee "/sys/bus/pci/devices/$s/driver_override" >/dev/null
        echo "$s" | sudo tee /sys/bus/pci/drivers/vfio-pci/bind >/dev/null || die "bind de $s ao vfio-pci falhou."
        ok "$s -> vfio-pci"
    done
else
    ok "SSD esta sozinho no grupo $GRUPO."
fi
[ -e /sys/module/vfio_pci/parameters/disable_idle_d3 ] && echo Y | sudo tee /sys/module/vfio_pci/parameters/disable_idle_d3 >/dev/null
for d in "$PORT" "$DEV"; do
    echo 0  | sudo tee "/sys/bus/pci/devices/$d/d3cold_allowed"  >/dev/null 2>&1 || true
    echo on | sudo tee "/sys/bus/pci/devices/$d/power/control"   >/dev/null 2>&1 || true
done
if [ -e "/sys/bus/pci/devices/$DEV/driver" ]; then
    DRV="$(basename "$(readlink "/sys/bus/pci/devices/$DEV/driver")")"
    info "Soltando $DEV do driver $DRV (sem descarregar o modulo, que pode estar 'em uso')."
    echo "$DEV" | sudo tee "/sys/bus/pci/drivers/$DRV/unbind" >/dev/null
fi
echo vfio-pci | sudo tee "/sys/bus/pci/devices/$DEV/driver_override" >/dev/null
echo "$DEV" | sudo tee /sys/bus/pci/drivers/vfio-pci/bind >/dev/null || die "bind ao vfio-pci falhou."
sleep 1
acha_cdev
ok "Ligado ao vfio-pci. cdev: $CDEV | power_state: $(cat /sys/bus/pci/devices/$DEV/power_state)"
info "Proximo passo: scripts/linux/05-check.sh"
