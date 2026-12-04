#!/bin/bash
set -e

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="/tmp/icbuilder-deb-build"
WINE_CACHE="$HOME/.cache/icbuilder-wine-portable"
WINE_URL="https://github.com"
OUT_DEB="$REPO_DIR/icbuilder-setup-linux-amd64-1.51.deb"

echo "=== 1. Проверка портативного Wine ==="
if [ ! -x "$WINE_CACHE/bin/wine" ]; then
    echo "Скачиваем портативный Wine в кэш..."
    mkdir -p "$WINE_CACHE"
    wget -O /tmp/wine-wow64.tar.xz "$WINE_URL"
    tar -xf /tmp/wine-wow64.tar.xz -C "$WINE_CACHE" --strip-components=1
    rm -f /tmp/wine-wow64.tar.xz
fi

echo "=== 2. Подготовка структуры .deb пакета ==="
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/DEBIAN"
mkdir -p "$BUILD_DIR/opt/icbuilder/app"
mkdir -p "$BUILD_DIR/usr/bin"
mkdir -p "$BUILD_DIR/usr/share/applications"
mkdir -p "$BUILD_DIR/usr/share/pixmaps"

# Копируем файлы программы из репозитория (исключая служебные файлы сборки и Git)
rsync -a --exclude='.git' --exclude='linux' --exclude='build-linux-deb.sh' --exclude='*.deb' "$REPO_DIR/" "$BUILD_DIR/opt/icbuilder/app/"

# Копируем портативный Wine
cp -a "$WINE_CACHE" "$BUILD_DIR/opt/icbuilder/wine"

# Копируем HD-иконку
cp "$REPO_DIR/linux/icbuilder.png" "$BUILD_DIR/usr/share/pixmaps/icbuilder.png"

echo "=== 3. Настройка эталонного префикса Wine и реестра ==="
export WINEPREFIX="$BUILD_DIR/opt/icbuilder/prefix"
export WINEDLLOVERRIDES="mscoree,mshtml="
export WINEDEBUG=-all

# Импортируем ваш файл активации реестра из корня репозитория
"$BUILD_DIR/opt/icbuilder/wine/bin/wine" regedit /S "$REPO_DIR/activate_icbuilder.reg"
"$BUILD_DIR/opt/icbuilder/wine/bin/wine" reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v RunAllow /t REG_SZ /d WinNT /f /reg:32 >/dev/null

# Масштаб интерфейса 192 DPI (HiDPI)
"$BUILD_DIR/opt/icbuilder/wine/bin/wine" reg add "HKCU\Control Panel\Desktop" /v LogPixels /t REG_DWORD /d 192 /f >/dev/null
"$BUILD_DIR/opt/icbuilder/wine/bin/wine" reg add "HKLM\System\CurrentControlSet\Hardware Profiles\Current\Software\Fonts" /v LogPixels /t REG_DWORD /d 192 /f >/dev/null

# Отключаем вызов браузера при нажатии F1 / Помощь
"$BUILD_DIR/opt/icbuilder/wine/bin/wine" reg delete "HKCR\htmlfile" /f >/dev/null 2>&1 || true
"$BUILD_DIR/opt/icbuilder/wine/bin/wine" reg delete "HKCR\.html" /f >/dev/null 2>&1 || true
"$BUILD_DIR/opt/icbuilder/wine/bin/wine" reg delete "HKCR\.htm" /f >/dev/null 2>&1 || true

# Завершаем фоновый wineserver перед упаковкой
"$BUILD_DIR/opt/icbuilder/wine/bin/wineserver" -w

echo "=== 4. Создание пускового скрипта, ярлыка и паспорта пакета ==="
cat << 'RUNEOF' > "$BUILD_DIR/usr/bin/icbuilder"
#!/bin/bash
export WINEPREFIX="/tmp/icbuilder-wine-$USER"
export WINEDLLOVERRIDES="mscoree,mshtml="
export WINEDEBUG=-all

if [ ! -d "$WINEPREFIX" ]; then
    cp -a /opt/icbuilder/prefix "$WINEPREFIX"
fi

cd /opt/icbuilder/app && exec /opt/icbuilder/wine/bin/wine ICBuilder.exe "$@"
RUNEOF
chmod 755 "$BUILD_DIR/usr/bin/icbuilder"

cat << 'DESKEOF' > "$BUILD_DIR/usr/share/applications/icbuilder.desktop"
[Desktop Entry]
Name=IC Builder
Comment=Симулятор цифровых логических схем (Кафедра №20)
Exec=icbuilder
Icon=icbuilder
Type=Application
Categories=Education;Electronics;Science;
Terminal=false
DESKEOF

cat << 'CTRLEOF' > "$BUILD_DIR/DEBIAN/control"
Package: ic-builder
Version: 1.51
Architecture: amd64
Maintainer: Sergey <sergey@local>
Description: IC Builder v1.51 Standalone Offline Edition (SPbSUT Dept. 20)
CTRLEOF

echo "=== 5. Сборка итогового .deb пакета ==="
dpkg-deb --build --root-owner-group "$BUILD_DIR" "$OUT_DEB"
rm -rf "$BUILD_DIR"

echo "Готово! Пакет собран: $OUT_DEB"
