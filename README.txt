SPATIAL 3D LAYOUT UPDATE

Заменить в проекте:
- gameplay/spatial_layout_generator.gd
- gameplay/spatial_level_builder.gd
- gameplay/spatial_layout_validator.gd

Добавить:
- tests/fixtures/spatial_test_matrix.json
- tests/fixtures/spatial_rooms_compact.json
- tests/fixtures/spatial_rooms_wide_hall.json
- tests/fixtures/spatial_rooms_long_archive.json
- tests/fixtures/spatial_rooms_large_chamber.json

clinic_3d.gd и QuestModel не меняются. Workbench и квестовые fixtures не меняются.

ЧТО ИЗМЕНИЛОСЬ
1. Пространственная сетка стала трёхмерной: N/E/S/W и два диагональных направления лестниц.
2. Узлы с шестью связями больше не отклоняются автоматически.
3. Если циклический граф нельзя уложить как строгую сетку соседних клеток, генератор использует spanning-tree embedding. Остальные связи строятся отдельными прямыми коридорами между портами.
4. У одной стены теперь может быть несколько проёмов. Порты распределяются вдоль стены, а коридор ориентируется между соответствующими смещениями на обоих концах.
5. Вертикальные связи строятся как лестницы с отдельными физическими ступенями и боковыми ограждениями. Это реальная коллизия, а не только смещение комнаты по Y.
6. Валидатор проверяет степень узла, вместимость портов, пересечения помещений в 3D и допустимость уклона лестниц.

ТЕСТИРОВАНИЕ
В Inspector у gameplay/clinic_3d.tscn меняйте quest_path и запускайте сцену через F6.
Проверяйте в таком порядке:
- res://tests/fixtures/re9_grace_basement.json
- res://tests/fixtures/re9_grace_care_center.json
- res://tests/fixtures/re2r_rpd.json
- res://tests/fixtures/re3_nemesis_clock_hospital.json
- res://tests/fixtures/sample_clinic.json

Матрица spatial_test_matrix.json фиксирует ожидаемые размеры и особенности сценариев.
Для проверки вариантов размеров комнат выставьте quest_path на sample_clinic.json,
а spatial_path на один из файлов:
- spatial_rooms_compact.json
- spatial_rooms_wide_hall.json
- spatial_rooms_long_archive.json
- spatial_rooms_large_chamber.json

ОГРАНИЧЕНИЯ ЭТОГО ЭТАПА
- Автоматическая раскладка не воспроизводит авторскую карту буквально. Она строит играбельную пространственную интерпретацию графа.
- Ветка fallback для циклических графов может проводить коридор по прямой через область другой комнаты. Это нужно проверить на RPD; полноценная A* маршрутизация коридоров будет отдельным этапом.
- Вертикальная связь сейчас распознаётся по разнице Y между центрами комнат и горизонтальному смещению. В существующих quest fixtures нет явной семантики лестницы/лифта, поэтому генератор может использовать вертикальные направления как способ разместить граф, а не как реконструкцию конкретного лифта.
- Визуализация лифта как движущейся платформы пока не реализована. Gate на вертикальном переходе остаётся обычной физической дверью в начале лестницы.
- Godot Editor не запускался в этой среде. Перед использованием проверьте скрипты через F6; ZIP и JSON проверены отдельно.
