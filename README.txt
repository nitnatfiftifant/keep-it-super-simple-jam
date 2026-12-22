LEVEL DESIGN MODEL — FIRST IMPLEMENTATION SLICE

Пакет накладывается на корень Godot-проекта, объединяя папки.

Файлы:
- abstract_level/model/level_design_model.gd — новая модель Level Design.
- abstract_level/model/level_model.gd — расширенный LevelModel с optional level_design layer.
- abstract_level/validation/level_design_validator.gd — структурная проверка нового слоя.
- tests/fixtures/sample_clinic_level_design.json — отдельная спецификация Level Design для sample_clinic.
- tests/level_design_regression_test.gd/.tscn — regression test.
- docs/level_design_model_v0.1.md — контракт модели и границы текущей реализации.

Проверка:
1. Распаковать содержимое архива в корень проекта с объединением папок.
2. Открыть tests/level_design_regression_test.tscn в Godot Editor.
3. Запустить сцену через F6.
4. Ожидается LEVEL DESIGN REGRESSION TEST PASSED.

Что проверяется:
- LevelDesignModel загружается в LevelModel как отдельный optional layer.
- Существующий LevelValidator продолжает независимо проверять Quest/Survival.
- LevelModel.validate_level_design() запускает новый LevelDesignValidator.
- Одна Quest Location может содержать несколько LevelSpaces.
- Transitions сопоставляются с квестовыми связями.
- Routes проверяются на существование и последовательность переходов.
- EventPlacements проверяются на совместимость с actions/entities/Quest Locations/Subplaces/Anchors.
- Намеренно удалённый Transition обнаруживается валидатором.

Тесты в Godot не запускались: в рабочем окружении нет исполняемого Godot. ZIP и JSON проверены статически. Существующий SpatialLayoutGenerator / SpatialLevelBuilder в этом пакете не меняются и пока не потребляют LevelDesignModel. Это намеренно: сначала вводится корректная модель дизайна, затем отдельным этапом будет реализован её Blockout Adapter.
