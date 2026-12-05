# Установка

## Этап 1. Установка компонентов AmneziaWG на хост

Поддерживаемая платформа:
- Ubuntu Server 24.04 LTS
- amd64 / x86_64
- systemd
- доступ root через sudo
- доступ к Ubuntu APT и официальному PPA Amnezia

Установщик `install.sh` выполняет подготовку хоста:

1. Проверяет ОС, архитектуру и права root.
2. Устанавливает заголовки текущего ядра и зависимости DKMS.
3. Подключает официальный PPA `ppa:amnezia/ppa`.
4. Устанавливает пакет `amneziawg`.
5. Проверяет `awg`, `awg-quick` и модуль ядра.
6. Загружает модуль `amneziawg`.
7. Создаёт каталоги проекта с безопасными правами.

Запуск:

```bash
cd /opt/telegram-socks5-gateway
git pull --ff-only
sudo bash install.sh
```

Проверка:

```bash
awg --version
modinfo amneziawg
lsmod | grep '^amneziawg '
```

## Этап 2. Безопасная подготовка клиентского профиля

**Реальный профиль, приватные ключи и PSK не передаются в GitHub и не отправляются в чат.** Профиль копируется администратором непосредственно на сервер.

Исходный профиль должен находиться здесь:

```text
/etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf
```

Защитить его:

```bash
sudo chown root:root /etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf
sudo chmod 600 /etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf
```

Проверить только метаданные, не выводя содержимое:

```bash
sudo stat -c 'Владелец: %U | Права: %a | Размер: %s байт' /etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf
```

Подготовить системный конфиг:

```bash
cd /opt/telegram-socks5-gateway
git pull --ff-only
sudo bash configure-awg.sh
```

Скрипт:
- читает профиль только локально;
- проверяет владельца root и права 600;
- проверяет обязательные поля и отклоняет shell hooks;
- создаёт системный конфиг `/etc/amnezia/amneziawg/awg0.conf`;
- устанавливает `Table = off`, чтобы `awg-quick` не добавлял маршруты автоматически;
- удаляет директиву DNS из производного конфига, чтобы не менять DNS хоста;
- проверяет синтаксис через `awg-quick strip`, не выводя его результат;
- не активирует туннель и не меняет маршруты, firewall, DNS или SSH.

Исходный профиль остаётся на месте и не изменяется. Скрипт отказывается перезаписывать уже существующий `awg0.conf`.

## Этап 3. Подготовка SOCKS5

После обновления репозитория:

```bash
cd /opt/telegram-socks5-gateway
git pull --ff-only
sudo bash configure-proxy.sh
```

Скрипт:
- определяет единственный IPv4 адрес интерфейса `eth0` и проверяет, что он частный (RFC1918);
- создаёт `/etc/telegram-socks5-gateway/secrets/proxy.env` с логином `telegram-bot` и случайным паролем;
- создаёт локальный `.env` с bind IP, портом и частными сетями для обратной маршрутизации;
- устанавливает права 600 и владельца root:root;
- не запускает контейнеры и не меняет маршруты или firewall хоста.

Пароль выводится только при первой генерации. Сохраните его в хранилище паролей. Пароль хранится вне Git, а `.env` исключён из Git. Этап можно пропустить: `deploy.sh` выполнит подготовку автоматически.

## Этап 4. Развёртывание

```bash
sudo bash deploy.sh
```

Проект создаёт один контейнер `awg`. Его entrypoint сначала устанавливает nftables kill switch, поднимает AWG и маршруты, а затем запускает 3proxy от непривилегированного пользователя. Это исключает гонку запуска VPN и прокси после перезагрузки.

VPN-контейнер использует стандартную Docker bridge-сеть. AWG endpoint должен быть числовым IPv4-адресом, а peer `AllowedIPs` должен включать `0.0.0.0/0`, и `[Interface] Address` должен включать IPv4-адрес. DNS endpoint до установления туннеля намеренно не используется. IPv6 остаётся включённым для совместимости с профилями; если `::/0` отсутствует, kill switch блокирует IPv6-выход через обычный Docker gateway.

Default route меняется только внутри сетевого namespace VPN-контейнера. На хосте остаётся исходный маршрут через `eth0`. Kill switch в namespace разрешает исходящий трафик через `awg0`, кроме UDP до endpoint AWG и established/related ответов клиентам в частных RFC1918-сетях. Источники клиентов не фильтруются.

Проверка состояния:

```bash
sudo docker compose ps
sudo docker compose logs --tail=100 awg
sudo docker compose exec awg ip route
sudo docker compose exec awg nft list table inet socks5_gateway
```

## Этап 5. Проверка SOCKS5

Подставьте локально сохранённый пароль:

```bash
curl --proxy socks5h://telegram-bot:ВАШ_ПАРОЛЬ@172.16.200.57:1080 https://api.ipify.org
```

Внешний IP должен быть VPN-адресом VPS. Проверить отказ без пароля и с неверным паролем.

Затем выполнить fail-closed тест: временно остановить AWG-интерфейс внутри VPN namespace и убедиться, что запрос через SOCKS5 перестаёт работать, а не выходит напрямую. Выполнять этот тест только после проверки SSH и готовности восстановить контейнер.

## Остановка

```bash
cd /opt/telegram-socks5-gateway
sudo docker compose down
```

Остановка удаляет контейнеры проекта и их сетевой namespace. Она не удаляет исходный профиль и системный файл `/etc/amnezia/amneziawg/awg0.conf`, не меняет host default route и не затрагивает остальные Compose-проекты.

## Границы production

Не считать проект production-ready до проверки:
1. AWG handshake и реального внешнего IP.
2. SOCKS5-аутентификации.
3. Доступности через внутренний IPv4 адрес сервера; источники не фильтруются.
4. DNS через туннель.
5. Fail-closed при падении AWG.
6. Сохранения SSH, основного маршрута хоста и существующих Docker-контейнеров.
7. Восстановления после перезагрузки.

Реальные VPN-профили, приватные ключи, пароли, токены и заполненные env-файлы запрещено загружать в GitHub.
