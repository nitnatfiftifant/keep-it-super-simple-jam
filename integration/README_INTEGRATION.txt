УСТАНОВКА SPATIAL COMPOSITION v0.2

1. Распаковать папки abstract_level, gameplay, workbench и tests в корень проекта,
   сохранив структуру каталогов.

2. Заменить существующий файл:
   workbench/topology_preview.gd
   на версию из архива.

   Изменённый скрипт автоматически добавляет Spatial Composition как новую вкладку
   в существующий InspectorTabs. Отдельная сцена Workbench и правки
   quest_workbench.tscn / quest_workbench.gd не нужны.

3. Запустить через Godot Editor (F6):
   res://tests/backbone_topology_to_spatial_composition_test.tscn

4. Открыть основной проект (F5), выбрать вкладку «Пространство» в инспекторе.
   Seed и число ветвей задаются независимо от вкладки «Топология».

ВАЖНО
- Скрипт topology_preview.gd заменяется целиком.
- Существующие LevelDesignModel, LevelDesignLayout, Blockout и генератор топологии
  не изменяются.
- Новый преобразователь не читает поле node.position из исходной топологии.
- Пространственные регионы пока не являются физическими помещениями.
