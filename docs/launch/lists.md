# Lists on GitHub

Three lists, one pull request each. Rules and numbers read 2026-12-26. None has zmenu yet, and nobody has suggested it to the first two.

## 1. awesome-mac

- **Where:** <https://github.com/jaywcjlove/awesome-mac> (about 121,800 stars)
- **When:** Tuesday, December 29, 2026 or later. 10 minutes. Combo Switcher goes in on January 18, so send this one first.
- **Rules:** [contributing guide](https://github.com/jaywcjlove/awesome-mac/blob/master/docs/CONTRIBUTING.md). One app per request, alphabetical, one sentence, no duplicates. "AI-assisted contributions are welcome". The guide asks for four languages; recent merges include Portuguese too.
- **Chance:** about 3 in 10. Of 427 requests opened December 10 to 17, 126 were merged by December 26, about a week after they came in.

Add one line to each file, in the Productivity part of Utilities, right after `Z`:

`README.md`

```md
* [zmenu](https://latentbyte.com/products/zmenu) - Native dmenu-style menu for shell scripts that lets you search piped-in lines and prints your pick. [![][OSS]](https://github.com/hamidzr/zmenu) ![][FREE]
```

`README-zh.md`

```md
* [zmenu](https://latentbyte.com/products/zmenu) - 类似 dmenu 的原生脚本菜单，可搜索通过管道传入的文本行，并输出所选内容。 [![][OSS]](https://github.com/hamidzr/zmenu) ![][FREE]
```

`README-ja.md`

```md
* [zmenu](https://latentbyte.com/products/zmenu) - パイプで渡した行を検索し、選んだ項目を出力する、シェルスクリプト向けの dmenu 風ネイティブメニュー。 [![][OSS]](https://github.com/hamidzr/zmenu) ![][FREE]
```

`README-ko.md`

```md
* [zmenu](https://latentbyte.com/products/zmenu) - 파이프로 전달한 줄을 검색하고 선택한 항목을 출력하는 셸 스크립트용 dmenu 스타일 네이티브 메뉴. [![][OSS]](https://github.com/hamidzr/zmenu) ![][FREE]
```

`README-pt.md`

```md
* [zmenu](https://latentbyte.com/products/zmenu) - Menu nativo no estilo do dmenu para scripts de shell, que pesquisa as linhas recebidas e imprime a escolhida. [![][OSS]](https://github.com/hamidzr/zmenu) ![][FREE]
```

Pull request title:

```text
Add zmenu to Productivity (EN/ZH/JA/KO/PT)
```

Pull request text:

```text
Adds zmenu, a native dmenu-style menu for shell scripts. I'm the developer. It's free and MIT licensed, installs through Homebrew on macOS 13 or later (tested on macOS 27, Apple silicon), and is not notarized by Apple. The translations are AI-assisted.
```

## 2. open-source-mac-os-apps

- **Where:** `applications.json` in <https://github.com/serhii-londar/open-source-mac-os-apps> (about 52,600 stars). Don't edit its README.
- **When:** Wednesday, December 30, 2026 or later. 5 minutes.
- **Rules:** [contributing guide](https://github.com/serhii-londar/open-source-mac-os-apps/blob/master/CONTRIBUTING.md). Keep the form's checklist under the text below. One request per app, alphabetical by title, description ends with a period. No AI rule.
- **Catch:** the pull request form has a box for "at least 5 stars", and zmenu has 2. Leave it unticked. Among the last 100 closed requests, six left it unticked: three were merged and three were closed.
- **Chance:** about even, because of the stars. Overall, 185 of 255 requests opened December 1 to 13 were merged by December 26. If you'd rather not risk it, wait until zmenu has 5 stars.
- No app there lists Zig yet. Their page builder accepts new languages.

Add it after Zigzag:

```json
        {
            "categories": [
                "utilities",
                "productivity"
            ],
            "icon_url": "https://raw.githubusercontent.com/hamidzr/zmenu/main/assets/icon.png",
            "languages": [
                "zig"
            ],
            "official_site": "https://latentbyte.com/products/zmenu",
            "repo_url": "https://github.com/hamidzr/zmenu",
            "screenshots": [
                "https://raw.githubusercontent.com/hamidzr/zmenu/main/docs/images/zmenu.png"
            ],
            "short_description": "Native dmenu-style menu for shell scripts: pipe in a list, search it in a popup, and get your pick on stdout.",
            "title": "zmenu"
        },
```

Pull request title:

```text
Add zmenu
```

Pull request text:

```text
Adds zmenu, a native dmenu-style menu for macOS shell scripts, written in Zig with AppKit. I'm the developer. MIT licensed. The repository is new and has fewer than 5 stars.
```

## 3. awesome-zig

- **Where:** the `### Utility` list in `README.md`, <https://github.com/zigcc/awesome-zig> (about 2,600 stars)
- **When:** the same day as number 2. 5 minutes.
- **Rules:** none written down. Entries made with AI tools often end with "AI-assisted.", so ours does. Remove it if it's wrong.
- **Chance:** good. Of the last ten closed requests, eight were merged, most within two days. These readers like Zig, and few will be looking for a menu.

Add at the end of the Utility list:

```md
- [hamidzr/zmenu](https://github.com/hamidzr/zmenu) - A native dmenu-style menu for macOS scripts, built with AppKit. AI-assisted.
```

Pull request title:

```text
Add hamidzr/zmenu to Utility
```
