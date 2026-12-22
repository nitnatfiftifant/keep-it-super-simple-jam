LEVEL DESIGN BLOCKOUT — IMPLEMENTATION SLICE 0.1

Этот пакет следует накладывать ПОСЛЕ level_design_first_slice.zip.
Он добавляет первый физический runtime для самостоятельной LevelDesignModel.
Старые clinic_3d.gd, SpatialLayoutGenerator и SpatialLevelBuilder не заменяются.

НОВЫЕ ФАЙЛЫ
- gameplay/level_design_layout_validator.gd
- gameplay/level_design_blockout_builder.gd
- gameplay/level_design_blockout.gd
- gameplay/level_design_blockout.tscn
- tests/fixtures/sample_clinic_level_design_layout.json
- tests/level_design_blockout_regression_test.gd
- tests/level_design_blockout_regression_test.tscn
- docs/level_design_blockout_v0.1.md

ЗАПУСК BLOCKOUT
1. Распаковать архив в корень проекта с объединением папок.
2. Открыть gameplay/level_design_blockout.tscn в Godot Editor.
3. Запустить сцену через F6.
4. Управление: WASD, мышь, Shift, E, Esc.

ЗАПУСК РЕГРЕССИОННОГО ТЕСТА
1. Открыть tests/level_design_blockout_regression_test.tscn.
2. Запустить через F6.
3. Ожидается LEVEL DESIGN BLOCKOUT REGRESSION TEST PASSED.

ЧТО ПОЯВИЛОСЬ
- LevelSpace физически отделён от Quest Location.
- В одной Quest Location может быть несколько LevelSpaces.
- Переходы прорезают проёмы в общих стенах; совпадающие сегменты стен объединяются.
- Locked Transition создаёт физически блокирующую дверь.
- EventPlacements и Semantic Anchors размещают интерактивные квестовые сущности.
- Вход в другой LevelSpace внутри той же Quest Location не вызывает лишний квестовый переход.
- При переходе между разными Quest Locations используется существующий TextSession.

ОГРАНИЧЕНИЯ 0.1
- Только axis-aligned прямоугольные пространства.
- Transition должен соединять совпадающие порты на противоположных сторонах двух пространств.
- Нет отдельных коридорных трасс, изгибов и произвольных полигонов.
- Односторонние и вертикальные переходы пока отклоняются валидатором.
- Нет автоматической пространственной генерации. Координаты fixture заданы вручную.
- Параметры target_properties пока не преобразуются в геометрию.

ВАЖНО
Godot в среде сборки отсутствует. ZIP и JSON проверены, геометрические координаты fixture проверены статически, но GDScript не компилировался и сцены не запускались. Сначала прогони обе F6-сцены; если появятся parser/runtime ошибки, пришли Output целиком. Не заменяй существующие старые spatial-файлы этим пакетом.
