# sharepoint-dl

**Русский** · [English](README.md)

Утилита для **параллельной загрузки** больших файлов по **HTTPS** с сайтов в стиле **SharePoint / OneDrive** (в том числе ссылок вида `download.aspx?…`). Несколько процессов **`curl`** запрашивают разные диапазоны байт (**`Range`**) по **HTTP/1.1**, затем части **склеиваются** в правильном порядке.

Такой режим полезен там, где **Aria2** и другие менеджеры с множеством соединений к **`download.aspx`** получают **`nghttp2 PROTOCOL_ERROR`** или сохраняют небольшой **HTML** вместо файла.

## Зависимости

- **bash**, **curl**, **awk**, **GNU date** (нужен **`%N`** для наносекунд)
- **Python 3** и пакет **browser-cookie3** — только если используете токены **`@…`** для чтения cookies из браузера. Виртуальное окружение создаётся автоматически в  
  **`$XDG_DATA_HOME/sharepoint-dl/venv`** (часто **`~/.local/share/sharepoint-dl/venv`**).

## Установка

```bash
git clone https://github.com/DataArchitectPro/sharepoint-dl.git
cd sharepoint-dl
make install PREFIX="$HOME/.local"
```

Добавьте **`~/.local/bin`** в **`PATH`**. Документация **`man`**:

```bash
man -M "$HOME/.local/share/man" sharepoint-dl
```

## Запуск

```text
sharepoint-dl [параметры] <cookies|@токен> <URL> <файл> [чанки]
```

- **cookies** — файл Netscape для **`curl`**, либо **токен** **`@auto`**, **`@firefox`**, **`@chrome`** и т.д. для импорта из локальных профилей браузера.
- **URL** — полная ссылка **`https://…`**.
- **файл** — куда сохранить результат.
- **чанки** — число параллельных диапазонов (по умолчанию **8**; параметр **`--parts`** имеет приоритет).

Ключевые параметры: **`--help`**, **`--version`**, **`--parts N`**, **`--merge-cookies`**, **`--keep-chunks`**, **`--cookie-domain`**, **`--verbose`**.

### Только экспорт cookies

```bash
sharepoint-dl browse-cookies --browser firefox sharepoint.com -o ./cookies.txt
```

## Переменные окружения

`COOKIE_DOMAIN`, `COOKIE_MERGE_ALL`, `KEEP_CHUNKS`, `VERBOSE` — см. **`man sharepoint-dl`** и **`sharepoint-dl --help`**.

## Безопасность

Файлы cookies — как пароли: не коммитьте их и не отправляйте третьим лицам.

## Удаление

```bash
make uninstall PREFIX="$HOME/.local"
```

## Публикация на GitHub

1. Установите [GitHub CLI](https://cli.github.com/), выполните **`gh auth login`**, либо экспортируйте **`GITHUB_TOKEN`** / **`GH_TOKEN`** (классический токен с правом **`repo`** или fine‑grained с доступом к репозиториям).

2. В корне проекта:

```bash
cd /path/to/sharepoint-dl
./tools/publish-github.sh
```

Скрипт создаёт **публичный** репозиторий **`sharepoint-dl`**, настраивает **`origin`** и пушит **`main`**. Другое имя репозитория: **`REPO_NAME=другое-имя ./tools/publish-github.sh`**

Вручную то же самое:

```bash
gh repo create sharepoint-dl --public --source=. --remote=origin --push
```

URL клонирования выше соответствует пользователю, с которым на этой машине настроен доступ по SSH (**DataArchitectPro**). Для форков замените пользователя в URL.

## Лицензия

MIT — см. файл [LICENSE](LICENSE).
