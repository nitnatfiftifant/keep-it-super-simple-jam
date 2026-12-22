RE3 D01 fixture update

В архиве два запускаемых через редактор скрипта.

1. Сначала откройте tests/re3_d01_fixture_update.tscn и запустите F6.
   Скрипт изменит существующий файл:
   tests/fixtures/re3_nemesis_clock_hospital.json

   Для действий open_balcony, open_chronos_gate и open_sickroom
   будет выставлено reveal_policy = "guaranteed".
   Другие данные fixture не меняются намеренно.

2. Затем откройте tests/re3_d01_fixture_regression_test.tscn и запустите F6.
   Тест проверит три политики, достижимость и отсутствие ошибок D01.
   Предупреждение tension budget не исправляется автоматически.

После выполнения проверьте Git diff у JSON-файла. Скрипт обновления
перезаписывает JSON с форматированием через JSON.stringify, поэтому
возможны косметические изменения отступов/порядка форматирования.

Скрипты не запускались в Godot в среде подготовки архива.
