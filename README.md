# Генератор абстрактных уровней — тестовая среда Godot

Проект Godot 4.x для разработки и проверки абстрактной модели игрового процесса и первых пространственных прототипов. Основной Workbench по-прежнему проверяет Quest/Survival-модели. Отдельная сцена Level Design Blockout строит ограниченную walkable 3D greybox-композицию из самостоятельной модели Level Design.

## Запуск

1. Откройте папку проекта в Godot.
2. Нажмите **F5**. Основная сцена — `workbench/quest_workbench.tscn`.
3. Выберите сценарий в верхнем списке.
4. Выберите демонстрационный маршрут и нажмите **«Демо-прохождение»**; **«Проверить модель»** проверяет текущий fixture, а **«Проверить весь набор»** валидирует сценарии и контрольные маршруты.
5. Для регрессионных проверок ядра откройте нужную сцену в `tests/` и запустите её через **F6**.

### Level Design Blockout

Для запуска нового пространственного прототипа откройте `gameplay/level_design_blockout.tscn` и нажмите **F6**.

Управление: WASD — движение, мышь — обзор, Shift — бег, E — взаимодействие, Esc — захват/освобождение мыши.

Blockout использует три независимых файла:
- `tests/fixtures/sample_clinic.json` — Quest/Survival;
- `tests/fixtures/sample_clinic_level_design.json` — Places, LevelSpaces, Transitions, Routes, Anchors и EventPlacements;
- `tests/fixtures/sample_clinic_level_design_layout.json` — физические позиции, размеры, проёмы и позиции Anchors.

Это ручная физическая компоновка, а не процедурная генерация. Сейчас поддерживаются прямоугольные пространства, расположенные в одной плоскости, и переходы через совпадающие порты на общих границах.

## Quest Workbench

Workbench показывает:

- структуру выбранного уровня: локации, сущности и действия;
- инспектор выбранного элемента с его типом, расположением, условиями и эффектами;
- состояние прохождения с отображаемыми именами, а не только внутренними ID;
- отдельную сводку survival-слоя;
- историю команд и результат их выполнения;
- статус завершения сессии;
- выбор демонстрационного маршрута;
- проверку набора fixtures и контрольных маршрутов.

Выбор в дереве хранит категорию элемента отдельно от ID. Это исключает ошибочную подстановку одноимённой сущности вместо локации или действия. Условия и эффекты в инспекторе представлены человекочитаемыми формулировками.

## Сценарии

**Базовые тесты ядра**

- `sample_clinic.json` — клиника, базовый сценарий.
- `optional_branch_sample.json` — клиника с необязательной веткой.
- `mission_only_sample.json` — миссия без пространственных локаций.

**Эталонные структуры immersive sim, sci-fi horror и RPG**

- `system_shock_2_engineering.json` — System Shock 2: Engineering Deck.
- `prey_break_out.json` — Prey: Break Out.
- `alien_isolation_san_cristobal.json` — Alien: Isolation: San Cristobal Medical Facility.
- `silent_hill_3_church_tarot.json` — Silent Hill 3: Church.
- `skyrim_forsworn_conspiracy.json` — Skyrim: The Forsworn Conspiracy.

**Эталонные survival-horror структуры**

- `re1_remake_mansion.json` — особняк Resident Evil / REmake.
- `re2r_rpd.json` — полицейский участок Resident Evil 2 Remake.
- `re3_nemesis_clock_hospital.json` — Resident Evil 3: Nemesis.
- `dino_crisis_facility.json` — Dino Crisis.
- `parasite_eve_day1.json` — Parasite Eve.
- `parasite_eve_2_route.json` — Parasite Eve II.
- `re9_grace_care_center.json` — Resident Evil Requiem, Care Center.
- `re9_grace_basement.json` — Resident Evil Requiem, Basement.

Fixtures представляют структурные реконструкции ограниченных сегментов, а не полные копии кампаний или точные геометрические карты. Вариативные предметы, кампании и версии игры требуют отдельной сверки перед расширением конкретного эталона.

## Архитектура

- `quest` — независимый квестовый слой: сущности, действия, условия, эффекты, цели, логические локации и граф прохождения.
- `survival` — необязательный слой угроз, ресурсов, лечения, столкновений, сохранений и размещений в резервных слотах. Он может ссылаться на квестовые ID, но не изменяет квестовые условия и эффекты.
- `level_design` — необязательный слой левел-дизайна: Places, Subplaces, LevelSpaces, Transitions, Routes, Sequences, Landmarks, Anchors и EventPlacements.
- `LevelDesignLayout` — отдельная физическая компоновка LevelSpaces и Anchors. Она не является частью QuestModel или Semantic Model.
- `QuestState` — состояние квестового прохождения. `WorldState` оставлен как совместимый наследник.
- `ReachabilitySolver` исследует достижимые квестовые состояния и ищет тупиковые ветви.
- `LevelValidator` проверяет Quest/Survival, ссылки, D01, резервные слоты, бюджет напряжения и достижимость.
- `LevelDesignValidator` проверяет самостоятельную модель левел-дизайна и её связи с QuestModel.
- `LevelDesignLayoutValidator` проверяет физическую компоновку пространств, переходов, ориентиров и anchors.
- `LevelDesignBlockoutBuilder` создаёт greybox-геометрию по LevelDesignModel и отдельному физическому layout.

Одна Quest Location может включать несколько LevelSpaces. Вход в другое LevelSpace внутри той же Quest Location не создаёт лишний квестовый переход.



## Границы текущей версии

Процедурная генерация, боевая симуляция, симуляция угроз и расчёт фактически потраченного HP пока не реализуются. Survival-содержимое пока служит структурным описанием давления и ресурсов; это ещё не полноценная симуляция боёвки. Резервные слоты проверяются структурно и по лимитам, но не заполняются генератором.

Level Design Blockout v0.1 поддерживает только прямоугольные axis-aligned LevelSpaces и переходы через совпадающие порты на противоположных границах. Нет отдельной трассировки коридоров, произвольных полигонов, вертикальных связей и односторонних физических переходов. Параметры `target_properties` пока не преобразуются в геометрию. Старый `SpatialLayoutGenerator` и `SpatialLevelBuilder` остаются отдельным legacy-прототипом и не используются новым Blockout.

Подробные ограничения и контракт Blockout описаны в `docs/level_design_blockout_v0.1.md`. Общая методология Level Design находится в `docs/level_design.txt`, концепция процедурной генерации — в `docs/procedural_level_doc.txt`, каталог эталонных сценариев — в `docs/SURVIVAL_HORROR_BENCHMARKS.md`.

- `docs/spatial_reference_studies_v0.1.md` — разбор пространственных структур Natural Selection 2 Tram, GTFO и Resident Evil 2 Remake RPD, выводы для архитектуры генератора и следующий topology prototype.
