# Подписанная и нотарифицированная macOS-сборка Open Room

Этот документ описывает требования и шаги для выпуска подписанного сертификатом **Developer ID Application** и нотарифицированного Apple образа `.app` / `.dmg` для **Open Room**.

## Что уже подготовлено в репозитории

- `entitlements/OpenRoom.entitlements` — минимальные права для **Hardened Runtime** (`com.apple.security.device.audio-input`, согласовано с `NSMicrophoneUsageDescription` в `Info.plist`).
- `scripts/check_notarization_prereqs.sh` — безопасная read-only проверка инструментов, entitlements и наличия сертификата/профиля нотарификации.
- `scripts/build_signed_notarized.sh` — скрипт сборки Universal-релиза (`arm64` + `x86_64`), аудита зависимостей (`otool -L`), подписи с `--options runtime --timestamp`, нотарификации и stapling для `.app` и `.dmg`, а также финальной проверки через `codesign`, `stapler` и `spctl`.
  - В подписанном `.dmg` не добавляется `HOW_TO_OPEN.txt` с обходом Gatekeeper.
  - Режим `--prepare-only` собирает и проверяет чистый неподписанный `dist/Open Room.app` без доступа к ключам и учётным данным.

## Почему нельзя завершить подпись и нотарификацию без действий пользователя

Для публичного распространения вне Mac App Store без предупреждений Gatekeeper Apple требует:

1. **Активное платное участие в Apple Developer Program** ($99/год) и принятие соглашений Apple Developer.
2. **Сертификат `Developer ID Application`** с приватным ключом в связке ключей (`login.keychain-db`).
   - Сертификат `Apple Development` (даже валидный) **не принимается** Apple Notary Service и Gatekeeper для распространения.
3. **Учётные данные для `xcrun notarytool`** (сохранённые в Keychain через `store-credentials`).

## Шаги, которые нужно выполнить пользователю вручную

### Шаг 1. Проверить/оформить Apple Developer Program
Убедитесь, что ваша учётная запись Apple имеет активное членство в **Apple Developer Program** (Account Holder может выпустить сертификат `Developer ID Application`).

### Шаг 2. Создать и установить сертификат `Developer ID Application`
1. В **Keychain Access** (*Связка ключей*) → *Certificate Assistant* → *Request a Certificate From a Certificate Authority…* создайте запрос CSR (сохраните на диск).
2. На портале https://developer.apple.com/account/resources/certificates/list нажмите **+** и выберите **Developer ID Application** (G2 Sub-CA).
3. Загрузите CSR, скачайте выданный `.cer` и дважды кликните по нему, чтобы импортировать в `login` Keychain.
4. Проверьте, что сертификат виден вместе с приватным ключом:
   ```bash
   security find-identity -v -p codesigning
   ```
   В выводе должна появиться строка вида:
   `Developer ID Application: <Имя / Организация> (<TEAM_ID>)`

### Шаг 3. Сохранить профиль учётных данных для `notarytool`
Выберите один из двух официальных способов Apple:

- **Вариант A (рекомендуемый — App Store Connect API Key):**
  1. Создайте API Key в App Store Connect (раздел *Users and Access → Integrations → App Store Connect API*, роль **Developer** или выше) и скачайте файл `AuthKey_<KEY_ID>.p8`.
  2. Сохраните профиль в Keychain:
     ```bash
     xcrun notarytool store-credentials "open-room-notary" \
       --key "/path/to/AuthKey_<KEY_ID>.p8" \
       --key-id "<KEY_ID>" \
       --issuer "<ISSUER_UUID>"
     ```
- **Вариант B (Apple ID + пароль приложения):**
  1. Создайте App-Specific Password на https://account.apple.com.
  2. Сохраните профиль в Keychain:
     ```bash
     xcrun notarytool store-credentials "open-room-notary" \
       --apple-id "<your-apple-id@example.com>" \
       --team-id "<TEAM_ID>"
     ```
     (`notarytool` запросит App-Specific Password интерактивно в терминале.)

### Шаг 4. Проверить готовность и запустить сборку
```bash
cd /path/to/open-room

# 1. Проверить все требования
NOTARY_PROFILE="open-room-notary" ./scripts/check_notarization_prereqs.sh

# 2. Собрать, подписать, нотарифицировать и проверить .app и .dmg
# (если сертификат Developer ID Application в Keychain один, SIGN_IDENTITY определится автоматически;
# при желании также можно задать BUNDLE_ID="com.yourdomain.openroom")
NOTARY_PROFILE="open-room-notary" ./scripts/build_signed_notarized.sh
```

## Примечание про будущую поддержку in-process AUv2 / VST3
Сейчас `PluginHostManager.swift` загружает Audio Units через `.loadOutOfProcess` (а VST3 только сканирует), поэтому приложению не требуется ослабление защиты `com.apple.security.cs.disable-library-validation`. Если в будущем будет добавлена прямая загрузка сторонних VST3/AUv2-библиотек внутрь процесса `OpenRoom`, потребуется добавить `com.apple.security.cs.disable-library-validation` в `entitlements/OpenRoom.entitlements`.
