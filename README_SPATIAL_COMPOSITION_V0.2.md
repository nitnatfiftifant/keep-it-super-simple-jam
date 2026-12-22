# Spatial Composition v0.2

## Цель

Первое преобразование `BackboneTopology -> SpatialCompositionModel` и отображение результата в существующем Workbench.

## Новые файлы

- `abstract_level/generation/backbone_topology_to_spatial_composition.gd`
- `workbench/spatial_composition_preview.gd`
- `workbench/spatial_composition_preview.tscn`
- `workbench/spatial_composition_canvas.gd`
- `tests/backbone_topology_to_spatial_composition_test.gd`
- `tests/backbone_topology_to_spatial_composition_test.tscn`

Также архив содержит обновлённый `workbench/topology_preview.gd`, который добавляет новую вкладку в существующий `InspectorTabs`.

## Принципы преобразования

1. `node.position` из BackboneTopologyGenerator полностью игнорируется. Это координаты схемы графа, не пространственные координаты.
2. Порядок backbone задаёт главную пространственную ось.
3. Положение ветвей выводится из `anchor_space_id`, порядка `space_ids` и индекса ветви.
4. Каждый топологический узел становится абстрактным регионом с нерегулярным восьмиугольным полигоном.
5. Каждое топологическое ребро становится коннектором с отдельными портами на границах двух регионов.
6. Рёбра `primary`, `secondary` и `loopback` сохраняют семантические роли.
7. `landmark` переносится в `SpatialCompositionModel.landmarks`.
8. Добавляются числовые поля `backbone_progress` и `optional_branch`.
9. Добавляется ограничение `preserve_topology_connectivity`.

## Что проверяет тест

- 500 комбинаций seed и branch_count;
- валидность каждой SpatialCompositionModel;
- соответствие количества регионов количеству узлов;
- соответствие количества коннекторов количеству рёбер;
- корректный стартовый регион;
- независимость геометрии от `node.position`;
- детерминированность преобразования.

## Ограничения v0.2

Это первичная геометрическая компоновка, а не полноценный spatial synthesis:

- пока нет устранения пересечений регионов;
- маршруты коннекторов не обходят препятствия;
- не проверяется пересечение маршрутов с чужими регионами;
- не анализируются поля видимости, плотности и напряжения;
- нет вертикальной композиции;
- не строится 3D Blockout и не проверяется физическая проходимость.

Следующий этап после прохождения регрессии: геометрический анализ размещения, устранение конфликтов и маршрутизация коннекторов. Не следует пока подключать этот результат к физическому Blockout.
