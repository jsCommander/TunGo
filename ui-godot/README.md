# TunGo — интерфейс Godot

Проект общего интерфейса VPN-клиента TunGo для Windows, macOS, Linux и Android.
VPN-ядро и обработка сетевых пакетов принадлежат Go-части приложения.

Перед первым открытием проекта соберите нативные компоненты:
`python3 ui-godot/scripts/build/build_ipc.py` из корня репозитория
при установленных Go, Godot и C-компиляторе. Он собирает C IPC-расширение,
отдельный Go-backend и worker; на macOS — universal ARM64/x86-64.
`--go` выбирает Go из `src/go.mod`, `--target linux|windows` и `--zig` — cross-build.

Дистрибутивы: `scripts/build/build_macos.py`, `build_linux.py` и `build_android.py`.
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
