# Level Design Model v0.1

Этот документ фиксирует первый реализованный контракт Level Design Model для проекта генератора уровней.

Он дополняет:
- `docs/level_design.txt` — методологию исследования и перехода от Design Rules к алгоритмам;
- `docs/procedural_level_doc.txt` — Level Design как основу пространственной генерации;
- `docs/SURVIVAL_HORROR_BENCHMARKS.md` — набор квестовых эталонов.

## 1. Связь с существующей архитектурой

`QuestModel` остаётся источником квестовой логики: действий, условий, эффектов, сущностей, логических локаций и beats.

`SurvivalModel` остаётся отдельным слоем угроз, ресурсов, столкновений и других survival-систем.

`LevelDesignModel` описывает, как игрок использует и воспринимает пространство: Places, Subplaces, LevelSpaces, Transitions, Routes, Sequences, Landmarks, Anchors и EventPlacements.

`LevelDesignModel` не содержит координат, мешей, коллизий или готовой планировки. Это намеренно: текущий этап отделяет описание игрового пространства от его геометрического воплощения.

`LevelModel` может содержать optional `level_design` layer. Для отдельной проверки предоставлен `LevelModel.validate_level_design()`. Существующий `LevelValidator` и `LevelModel.validate_structure()` остаются ответственными за Quest/Survival-контракт и не блокируют анализ достижимости из-за ошибок нового дизайнерского слоя. Валидаторы запускаются независимо, а результаты объединяются на уровне Workbench или regression test. Старые fixtures без `level_design` продолжают работать по прежнему контракту.

## 2. Главная граница моделей

Quest Location не является физической комнатой.

Несколько LevelSpaces могут ссылаться на одну Quest Location через `quest_location_id`. Это позволяет разделить одну логическую область на подход, рабочую зону и место хранения, не меняя существующие квестовые действия.

Place не является LevelSpace. Place задаёт функциональный или нарративный контекст. LevelSpace задаёт участок пространства, который игрок воспринимает и использует. Один LevelSpace может ссылаться на несколько Places через `place_ids`, а один Place может присутствовать в нескольких LevelSpaces.

Subplace уточняет функциональную область Place. LevelSpace перечисляет доступные внутри него Subplaces через `subplace_ids`.

Transition связывает два LevelSpaces. Если он пересекает границу разных Quest Locations, он обязан явно указать `quest_connection` с исходной и целевой Quest Location. Такая связь должна существовать в QuestModel. Gate на Transition должен совпадать с gate на соответствующем квестовом соединении.

## 3. JSON-контракт

`level_design` является отдельным корневым слоем рядом с `quest` и `survival`:

```json
{
  "quest": {},
  "survival": {},
  "level_design": {
    "schema_version": 1,
    "level_id": "same_id_as_quest",
    "places": [],
    "subplaces": [],
    "spaces": [],
    "transitions": [],
    "routes": [],
    "sequences": [],
    "landmarks": [],
    "anchors": [],
    "event_placements": [],
    "constraints": []
  }
}
```

### Places

Минимальные поля:
- `id`;
- `name`;
- `function_tags` — массив функциональных характеристик.

Дополнительно можно указать `context_tags` и `parent_id`.

### Subplaces

Минимальные поля:
- `id`;
- `place_id`;
- `role`;
- `affordances`.

### LevelSpaces

Минимальные поля:
- `id`;
- `name`;
- `spatial_role`;
- `quest_location_id` — опциональная ссылка на логическую локацию QuestModel;
- `place_ids`;
- `subplace_ids`;
- `affordances`;
- `target_properties`.

`target_properties` — декларативные целевые характеристики. Это ещё не геометрия и не фактические метрики.

### Transitions

Минимальные поля:
- `id`;
- `from_space_id`;
- `to_space_id`;
- `kind`;
- `directionality`: `bidirectional` или `one_way`;
- `route_roles`.

Если переход соединяет разные Quest Locations, задаётся:

```json
"quest_connection": {
  "from_location_id": "source_location",
  "to_location_id": "target_location"
}
```

При наличии `gate_id` валидатор проверяет, что сущность существует, имеет `type: gate` и согласована с соответствующим квестовым соединением.

### Routes

Route — декларативная последовательность LevelSpaces и Transitions.

`transition_ids` должен содержать на один элемент меньше, чем `space_ids`. Каждый Transition должен соединять соответствующую пару последовательных пространств с учётом directionality.

Роли маршрутов пока являются свободными строковыми значениями: `primary`, `secondary`, `exploration`, `return`, `escape`, `tactical`, `optional` и другие.

### Sequences

Sequence описывает дизайнерский паттерн или последовательность пространств. Может ссылаться на `beat_ids` существующего QuestModel.

### Landmarks

Landmark назначается LevelSpace и может декларировать `visible_from_space_ids`. На текущем этапе это требование, а не проверенный факт геометрической видимости.

### Anchors

Anchor задаёт тип будущей физической точки размещения внутри Subplace, допустимые типы сущностей и требования. Координат у Anchor на этом этапе нет.

### EventPlacements

Связывает квестовые действия и/или сущности с LevelSpace, Subplace и Anchor.

Валидатор проверяет:
- существование действия и сущности;
- соответствие их Quest Location назначенному LevelSpace;
- соответствие action.target_id назначенной сущности;
- принадлежность Subplace LevelSpace;
- принадлежность Anchor Subplace;
- совместимость типа сущности с accepted_entity_types Anchor.

### Constraints

Пока хранятся декларативно:
- `id`;
- `rule_id`;
- `strength`: `hard`, `soft` или `contextual`;
- `target_ids`;
- `parameters`.

В текущем срезе валидатор проверяет структуру и ссылки, но ещё не интерпретирует `rule_id` и не решает сами пространственные ограничения. Для этого сначала будет сформирован каталог Design Rules.

## 4. Что уже реализовано

- Разбор отдельного LevelDesignModel из Dictionary.
- Optional `level_design` layer в LevelModel.
- Независимая структурная проверка нового слоя через `LevelModel.validate_level_design()` и `LevelDesignValidator`.
- Сохранение существующего Quest/Survival LevelValidator без изменения его семантики.
- Проверка ID и ссылок Places, Subplaces, LevelSpaces, Transitions, Routes, Sequences, Landmarks, Anchors, EventPlacements и Constraints.
- Проверка связи Transition с Quest Location и Gate.
- Проверка последовательностей маршрута.
- Проверка размещения действий и сущностей по логическим локациям.
- Fixture клиники, демонстрирующий 8 LevelSpaces поверх 4 Quest Locations.
- Отдельный regression test для валидного пакета и намеренно сломанной ссылки маршрута.

## 5. Чего пока нет

- Генерации Places или LevelSpaces.
- Автоматической оценки дизайнерских правил.
- Алгоритмической интерпретации Constraints.
- Геометрии и физических координат в LevelDesignModel.
- Построения blockout по LevelDesignModel.
- Видимости, Navigation Mesh и анализа столкновений.
- Автоматического размещения Anchor в геометрии.
- Runtime-обновления текущего LevelSpace независимо от Quest Location.

Текущий `SpatialLayoutGenerator` и `SpatialLevelBuilder` пока работают по старому контракту. Их не следует считать потребителями нового LevelDesignModel до отдельной интеграции.

## 6. Следующий этап

Следующий этап — Spatial Layout / Blockout Adapter, который будет принимать QuestModel + LevelDesignModel и выдавать отдельную пространственную раскладку LevelSpaces и Transitions. Он не должен выводить физические комнаты напрямую из QuestModel.locations.

До этого необходимо уточнить каталог первых Design Rules и проверить его на эталонах RE1 Mansion, RE2 RPD, GTFO и Natural Selection 2.
