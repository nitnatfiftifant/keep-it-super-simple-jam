# Multi-Level Blockout v0.3.2 — Lower East Wall

## Исправление

В fixture `atrium_ground` имел `open_side: "east"`. Builder трактует это буквально и не создаёт восточную стену нижнего атриума. Но восточный проход нужен только на верхнем этаже: `atrium_gallery` открыт на восток, а `east_overlook` открыт на запад. Под верхним `east_overlook` нижний атриум должен быть закрыт.

В v0.3.2 у `atrium_ground` убран `open_side: "east"`, поэтому builder создаёт восточную стену на нижнем уровне. Верхняя галерея и восточная обзорная зона остаются соединёнными через горизонтальный проход.

Добавлена регрессионная проверка, запрещающая открывать восточную сторону нижнего атриума.

## Установка

Заменить файлы из архива, сохраняя пути:
- `tests/fixtures/multilevel_atrium_layout.json`
- `tests/multilevel_layout_validator_test.gd`

Сначала запустить `tests/multilevel_layout_validator_test.tscn` через F6, затем `gameplay/multilevel_blockout.tscn`.

Изменение касается fixture и теста. Builder не менялся. GDScript не запускался в Godot при подготовке архива.
