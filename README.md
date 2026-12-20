# Контрольная работа № 2. Развёртывание Nextcloud в Yandex Cloud

Кирилл Аверьянов, группа 11-307 · [Условия задания](https://docs.itiscl.ru/vvot/2026-2027/cw/cw02/index.html)

## [▶ Смотреть обе части контрольной работы на Яндекс Диске](https://disk.360.yandex.ru/d/B-IJKIymUZUhhA)

1. **20 декабря, 23:13** — разбор кода и создание инфраструктуры в Yandex Cloud.
2. **21 декабря, 00:32** — установка Nextcloud, проверка сервиса и удаление ресурсов.

## Пояснение к видеозаписям

Здравствуйте!

Прошу прощения, что не сразу отправил ссылку на Яндекс Диск. За городом у меня по вечерам часто бывают перебои с интернетом. Возможно, провайдер в это время ограничивает связь. Во время записи мне несколько раз не удалось подключиться к серверу по SSH. Пришлось прервать демонстрацию и перейти на мобильный интернет, поэтому я не успел вовремя загрузить видео.

В первой части я показываю код и создание инфраструктуры через Terraform. Затем я пересоздал виртуальную машину, поэтому во второй части IP-адрес изменился. Там я показываю установку и проверку Nextcloud, повторный запуск без изменений и удаление ресурсов.

Понимаю, что по заданию нужно было уложиться в один 15-минутный скринкаст. Буду благодарен, если вы сможете учесть эти обстоятельства и принять работу в двух частях.

## Как устроен проект

Terraform создаёт инфраструктуру в Yandex Cloud. Скрипт PowerShell передаёт адрес сервера и доменное имя в Ansible. Ansible подключается по SSH и устанавливает Nextcloud 30.0.17 на виртуальную машину с Ubuntu 24.04.

| Файл | Назначение |
|---|---|
| [terraform/main.tf](terraform/main.tf) | Создаёт сеть, подсеть, группу безопасности, прерываемую ВМ и A-запись `files.vvot23.itiscl.ru` в существующей зоне `vvot23.itiscl.ru`. Возвращает `vm_public_ip` и `domain`. |
| [cw.cmd](cw.cmd) и [cw.ps1](cw.ps1) | Запускают команды проекта из Windows. При `cw install` скрипт получает значения из Terraform и формирует `ansible/inventory.ini` с адресом ВМ, пользователем `ubuntu` и доменом. |
| [Dockerfile](Dockerfile) | Собирает локальный образ с Ansible, SSH-клиентом и `dig`. Сам Nextcloud работает на ВМ. |
| [ansible/playbook.yml](ansible/playbook.yml) | Устанавливает Apache 2.4, PHP 8.3 и PostgreSQL 16, создаёт роль и базу данных `nextcloud`, скачивает [официальный архив](https://download.nextcloud.com/server/releases/nextcloud-30.0.17.zip) и запускает установку через `occ`. |
| [ansible/templates/nextcloud.conf.j2](ansible/templates/nextcloud.conf.j2) | Задаёт виртуальный хост Apache. Домен используется как `ServerName`, публичный IP — как `ServerAlias`. Оба адреса добавляются в `trusted_domains` Nextcloud. |

Приложение находится в `/var/www/nextcloud`, а пользовательские файлы хранятся отдельно в `/var/www/nextcloud-data`. При повторном запуске Ansible проверяет наличие `config/config.php` и пропускает первоначальную установку, если Nextcloud уже настроен. При изменении конфигурации обработчик Ansible перечитывает настройки Apache.

## Запуск из CMD в корне проекта

Понадобятся Docker Desktop с Linux-контейнерами, Terraform 1.5–1.x, авторизованный Yandex Cloud CLI (`yc`) с выбранным облаком и каталогом, а также SSH-ключ без запроса пароля. По умолчанию используется зона `ru-central1-d`.

На другом компьютере добавьте `yc` и `terraform` в `PATH`. Укажите путь к приватному ключу в `NC_KEY`, а к соответствующему публичному ключу — в `TF_VAR_public_key_path`. Переменные `TF_VAR_zone` и `TF_VAR_cidr` позволяют изменить зону и диапазон подсети. Если в корне есть `local.tfrc`, скрипт использует его для подключения зеркала провайдера.

| Команда | Что проверить |
|---|---|
| `cw check` | Доступны инструменты и оба ключа. В зоне `ru-itiscl-vvot23` свободно имя `files`, а диапазон `10.23.42.0/24` не пересекается с существующими подсетями. |
| `cw build` | Docker собрал образ, проверка синтаксиса playbook прошла успешно. |
| `cw plan` | Terraform прошёл инициализацию и проверку конфигурации. Первый план содержит пять новых ресурсов. |
| `cw apply` | После проверки и подтверждения плана Terraform вывел IP-адрес и домен. |
| `cw install` | Ansible подключился по SSH и завершил установку с `failed=0`. |
| `cw verify` | Результат `dig` совпадает с IP виртуальной машины. По IP и домену сервер возвращает HTTP 200 или 302, а `status.php` подтверждает версию 30.0.17 и отключённый режим обслуживания. TTL записи — 600 секунд. |

Для работы Terraform скрипт получает IAM-токен через `yc` и передаёт его в переменной `YC_TOKEN`. При первом запуске `cw install` скрипт генерирует пароли, сохраняет их в зашифрованном виде в `%LOCALAPPDATA%\vvot23-cw2` и передаёт Ansible через `NC_DB_PASSWORD` и `NC_ADMIN_PASSWORD`. Повторяйте запуск из того же профиля Windows.

## Проверка Nextcloud и повторный запуск

Откройте `http://files.vvot23.itiscl.ru/` и `http://<IP>/`, подставив адрес из `vm_public_ip`. Войдите как `admin`. Команда `admin.cmd` копирует пароль в буфер обмена. После вставки очистите буфер. Учебный стенд работает по HTTP без TLS, поэтому используйте только тестовые данные.

Загрузите файл в Nextcloud и повторите `cw apply` и `cw install`. При неизменной конфигурации Terraform должен показать `No changes`, а Ansible — `changed=0` и `failed=0`. Обновите страницу и убедитесь, что файл по-прежнему открывается.

## Проверка на сервере по SSH

Подключитесь через `ssh -i "%USERPROFILE%\.ssh\vvot23" ubuntu@IP`, подставив адрес ВМ. При другом пути укажите соответствующий приватный ключ.

```bash
sudo ls -ld /var/www/nextcloud /var/www/nextcloud-data
apache2 -v
sudo apache2ctl configtest
sudo apache2ctl -S
cat /etc/apache2/sites-available/nextcloud.conf
ls -l /etc/apache2/sites-enabled/
php -v
php -m
sudo -u postgres psql -P pager=off -d nextcloud -c 'SHOW server_version;' -c '\l nextcloud' -c '\du nextcloud'
sudo -u postgres psql -P pager=off -d nextcloud -c "SELECT tablename, tableowner FROM pg_tables WHERE schemaname='public' ORDER BY tablename LIMIT 5;"
sudo -u www-data php /var/www/nextcloud/occ status
sudo -u www-data php /var/www/nextcloud/occ config:system:get trusted_domains
```

## Завершение

После демонстрации выполните `cw destroy` и проверьте список перед подтверждением. ВМ, её диск с данными, A-запись, группа безопасности, подсеть и сеть будут удалены. Исходная зона должна сохраниться. Проверьте через `cw check`. Не удаляйте локальный state до завершения очистки.
