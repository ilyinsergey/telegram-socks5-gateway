# Telegram SOCKS5 Gateway

Корпоративный SOCKS5-шлюз для внутренних сервисов предприятия с выходом через AmneziaWG VPN.

> **Статус: подготовлена первая изолированная Docker-схема.** До production необходимы тесты на целевом сервере, включая fail-closed при падении туннеля.

## Цель

Внутренние приложения подключаются к одному SOCKS5 endpoint. Трафик через прокси выходит в интернет только через AmneziaWG-туннель до VPS. Основной маршрут Ubuntu-сервера и SSH не зависят от VPN.

## Архитектура

- AmneziaWG kernel module установлен на хосте.
- VPN-интерфейс `awg0` создаётся внутри отдельного network namespace контейнера.
- В этом namespace default route указывает на AWG, а nftables kill switch запрещает прямой выход.
- Один контейнер поднимает AWG, устанавливает nftables kill switch и только после этого запускает 3proxy с авторизацией от непривилегированного пользователя.
- Порт привязывается к внутреннему IPv4 адресу интерфейса `eth0`; источники клиентов не фильтруются.
- Host default route, host DNS, SSH и существующие Docker bridge-сети не меняются.
- Проект не настраивает iptables.

## Подготовка

### Этап 1. Установка AmneziaWG на хост

```bash
cd /opt/telegram-socks5-gateway
git pull --ff-only
sudo bash install.sh
```

### Этап 2. Локальный профиль AWG

Реальный профиль хранится только на сервере:

```text
/etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf
```

Права:

```bash
sudo chown root:root /etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf
sudo chmod 600 /etc/telegram-socks5-gateway/secrets/amnezia-awg0.conf
```

Подготовить системный конфиг:

```bash
git pull --ff-only
sudo bash configure-awg.sh
```

Скрипт создаёт `/etc/amnezia/amneziawg/awg0.conf` с `Table = off`, проверяет синтаксис и не запускает VPN.

### Этап 3. SOCKS5 credentials и локальная конфигурация

```bash
cd /opt/telegram-socks5-gateway
git pull --ff-only
sudo bash configure-proxy.sh
```

Скрипт создаёт локальные файлы:
- `.env` — IP привязки, порт и частные сети для обратной маршрутизации;
- `/etc/telegram-socks5-gateway/secrets/proxy.env` — логин и случайный пароль SOCKS5.

Оба файла имеют права 600; пароль хранится вне Git. Этот шаг можно пропустить: `deploy.sh` автоматически вызовет `configure-proxy.sh`, если локальная конфигурация ещё не создана. Сохраните пароль, который скрипт покажет при первой генерации.

### Этап 4. Развёртывание

```bash
sudo bash deploy.sh
```

Скрипт проверяет Compose-файл и свободный порт, собирает образ VPN namespace, запускает AWG и SOCKS5, ожидает успешной HTTPS-проверки через VPN и готовности TCP-порта SOCKS5.

## Параметры по умолчанию

- SOCKS5: TCP/1080.
- Bind IP: IPv4 интерфейса `eth0`, автоматически обнаруженный при подготовке.
- Обратные маршруты к частным сетям: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`.
- DNS: 1.1.1.1 и 1.0.0.1 через AWG namespace.
- IPv6 направляется через AWG только при наличии `::/0` в peer; иначе его прямой выход блокируется.
- AWG endpoint должен быть числовым IPv4.
- Peer `AllowedIPs` должен содержать `0.0.0.0/0`.

## Проверки

```bash
sudo docker compose ps
sudo docker compose logs --tail=100 awg
sudo docker compose exec awg ip route
sudo docker compose exec awg nft list table inet socks5_gateway
```

Проверка внешнего IP:

```bash
curl --proxy socks5h://telegram-bot:ВАШ_ПАРОЛЬ@172.16.200.57:1080 https://api.ipify.org
```

Подставить пароль локально. Не отправлять его в чат.

## Остановка

```bash
cd /opt/telegram-socks5-gateway
sudo docker compose down
```

## Статус production

Не считать production-ready до успешной проверки:
- AWG handshake и фактического VPN egress;
- SOCKS5 auth и доступность на внутреннем IPv4 адресе;
- внешнего IP через SOCKS5;
- fail-closed при отключении AWG;
- сохранения SSH, host default route и существующих контейнеров;
- восстановления после перезагрузки.

Подробности: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Безопасность

Никогда не публикуйте реальные AmneziaWG профили, приватные ключи, PSK, SOCKS5 пароли или заполненные env-файлы. Если секрет попал в Git, его следует считать скомпрометированным и заменить, даже если коммит затем удалён.

## Лицензия

MIT. См. LICENSE.
