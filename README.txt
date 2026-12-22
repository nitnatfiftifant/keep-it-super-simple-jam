LEVEL STRUCTURE WORKBENCH - FIRST SLICE

Добавить в проект:
  gameplay/level_structure_workbench.gd
  gameplay/level_structure_workbench.tscn
  gameplay/level_structure_map_canvas.gd

Запуск:
  Открыть gameplay/level_structure_workbench.tscn в Godot Editor и нажать F6.

Использует существующие fixtures:
  tests/fixtures/sample_clinic.json
  tests/fixtures/sample_clinic_level_design.json
  tests/fixtures/sample_clinic_level_design_layout.json

Возможности:
- Пространственная карта сверху с реальными координатами из Spatial Layout.
- Отображение LevelSpaces, переходов, маршрутов, anchors, landmarks и spawn.
- Переключение видимости слоёв.
- Масштабирование колесом и перемещение средней кнопкой мыши.
- Иерархия Quest Locations, Places, LevelSpaces, Transitions, Routes, Anchors, Event Placements и Landmarks.
- Инспектор показывает логические данные и физические координаты.
- Диагностика стартового пространства и базовая сводка структуры.

Ограничения:
- Это первый 2D structural/spatial inspector, не редактор данных.
- Floor selector, 3D viewport, видимость и tension heatmaps, выбор переходов кликом и диагностика реальных линий видимости пока не реализованы.
- Схема отображает данные моделей, а не пытается восстанавливать структуру из мешей.
- Проверка запуска Godot не выполнялась в этой среде.
