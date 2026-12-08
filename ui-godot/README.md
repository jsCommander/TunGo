# TunGo — интерфейс Godot

Проект общего интерфейса VPN-клиента TunGo для Windows, macOS, Linux и Android.
VPN-ядро и обработка сетевых пакетов принадлежат Go-части приложения.

Перед первым открытием проекта соберите нативные компоненты:
`python3 ui-godot/scripts/build/build_ipc.py` из корня репозитория
при установленных Go, Godot и C-компиляторе. Он собирает C IPC-расширение,
отдельный Go-backend и worker; целевая ОС по умолчанию совпадает с текущей.
На macOS собираются universal ARM64/x86-64, на Linux и Windows — x86-64.
`--go` или `GO_BIN` выбирает Go из `src/go.mod`, `--target linux|windows`
и `--zig /path/to/zig` — cross-build. На Linux x86-64 без `--zig` используется
системный `cc` (или `CC`); Zig позволяет собрать C-мост под glibc 2.31.

Дистрибутивы: `scripts/build/build_macos.py`, `build_linux.py` и `build_android.py`.
macOS: `python3 ui-godot/scripts/build/build_macos.py` из корня репозитория
создаёт universal `TunGo.app`, `TunGo-<версия>-macos-universal.dmg`, исходники и SHA-256.
Нужны macOS, Go, Godot и macOS export templates той же версии, что и Godot;
`--go` и `--godot` выбирают инструменты, `--output` — новый каталог сборки.
Для установки откройте DMG, перетащите `TunGo.app` в «Программы» и извлеките образ.
Подпись по умолчанию локальная (ad-hoc); публичное распространение без ручного
разрешения Gatekeeper требует Developer ID и notarization Apple.
PNG для трея пересоздаются графическим запуском `scripts/art/export_frog_icons.gd`
с аргументами `-- --test-profile --tray-icons`; используются исходная сцена лягухи
и её настоящие шейдеры зрачков и окраски.

Linux-пакет: `python3 ui-godot/scripts/build/build_linux.py` из корня репозитория.
Для cross-build или C-моста под glibc 2.31 добавьте `--zig /path/to/zig`;
нужны Go, Godot и Linux export templates той же версии, что и Godot.
`--output` задаёт новый каталог пакета; без него используется `releases/linux-<версия>`.
Компилятор и остальные компоненты пакета могут иметь свои требования к системе:
локальная сборка через `cc` не обещает совместимость со старой glibc.

Графический Linux setup: добавьте `--binarycreator /path/to/QtIFW/bin/binarycreator`
к Linux-сборке или упакуйте готовый каталог через
`python3 ui-godot/scripts/build/build_linux_setup.py --bundle releases/linux-<версия> --output releases/TunGo-Setup.run --binarycreator /path/to/binarycreator`.
Нужны Qt Installer Framework и Podman либо Docker; библиотеки мастера включаются
в `.run` из Debian 12. Для cross-packaging передайте Linux x86-64 `--installerbase`.
`--runtime` повторно использует каталог runtime предыдущей упаковки.
Setup рассчитан на Linux x86-64 с glibc 2.36+ (Debian 12+, Ubuntu 24.04+,
Fedora 43+, актуальные Arch/Manjaro).
Пользователь открывает `.run` и нажимает «Установить»; при необходимости разрешает
выполнение файла в его свойствах. Установщик запрашивает системные права,
ставит приложение и worker, создаёт ярлыки запуска и удаления. Недостающие
сетевые зависимости Ubuntu/Debian, Fedora, Arch/Manjaro устанавливаются штатным
менеджером пакетов и могут потребовать интернет. Нужен графический механизм
администраторской авторизации. Перед установкой и удалением закройте TunGo.
Профили при удалении сохраняются; интерфейс запускается без sudo.
Во время установки сразу открыт журнал с реальными стадиями и выводом
менеджера пакетов. После завершения его можно просмотреть перед нажатием «Далее».
Для пересоздания графики мастера используйте `scripts/art/export_frog_icons.gd`
и `scripts/art/export_linux_setup_art.py` (Pillow нужен только для экспорта PNG).
Переводы кнопок и стадий находятся в `scripts/build/linux_setup/tungo_ru.ts`;
после правки пересоберите соседний `.qm` через Qt `lrelease`.
Проверка настоящего setup в одноразовых контейнерах:
`LINUX_SETUP=/absolute/path/TunGo-Setup.run python3 ui-godot/tests/linux_setup_test.py`.

Android собирается только для ARM64 (`arm64-v8a`), требует JDK 17, Android SDK 36,
NDK 29 и export templates выбранного Godot. Передайте `--output` с новым каталогом
для сборки APK; без него собираются только нативные библиотеки и AAR.
APK для локального тестирования подписывается отдельным тестовым ключом;
`--release` выбирает `ANDROID_RELEASE_KEY` из окружения.
`python3 ui-godot/scripts/build/publish_fd.py` из корня репозитория собирает релиз
и публикует его в общий F-Droid-каталог, увеличивая patch-версию.
Go задаётся через `GO_BIN` или `--go`; [подпись и публикация](docs/ARCHITECTURE.ru.md#сборка-и-f-droid-каталог).
Старый `build_native.py` относится к прежней in-process C ABI, не к IPC-релизу.

## Тесты

Пользовательские сценарии используют сценовый `TestSuite` из `game_kit/components/testing/`.
Из `ui-godot/` можно запустить сцену напрямую:

```sh
godot --path . res://tests/navigation_test.tscn -- --test-profile
godot --path . res://tests/navigation_test.tscn -- --test-profile --list-tests
godot --path . res://tests/navigation_test.tscn -- --test-profile '--test=Navigation and appearance > opens every phone section from Settings and returns Home'
```

`python3 tests/godot_diagnostics_test.py` — необязательный общий запуск с импортом
и проверкой полных логов. `--scene tests/home_test.tscn` выбирает отдельную сцену.
Для графической проверки уберите `--headless`, если добавляли его, и передайте
`--capture-ui`; снимки сохраняются в `temp/ui-review/`.
Тесты внешних контрактов утилит запускаются отдельно, без Godot:
`python3 -m unittest discover -s tests/unit -p '*_test.py'`.
Контракты backend и IPC проверяются отдельно Go-тестами в `src/`.

## Документация

- [Архитектура](docs/ARCHITECTURE.ru.md) — слои, папки, сервисы и платформенная интеграция.
- [Бизнес-термины](docs/BUSINESS_ENTITIES.ru.md) — профили, клиенты, подключения и состояния.
- [Ресурсы и данные](docs/RESOURCES.ru.md) — модели Godot, конфигурация, хранение и контракты.
