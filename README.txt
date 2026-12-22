Level Design Console Report
===========================

Добавляет подробный текстовый отчёт в Godot Output при запуске Level Design Blockout.
Никаких окон, вкладок, UI или изменения игровой камеры.

Файлы в архиве:
  gameplay/level_design_console_report.gd

Установка:
1. Скопируй gameplay/level_design_console_report.gd в одноимённую папку проекта.
2. Открой gameplay/level_design_blockout.gd.
3. Добавь preload рядом с остальными const:

   const ConsoleReportScript = preload("res://gameplay/level_design_console_report.gd")

4. В _ready(), сразу после успешного builder.build(...), добавь:

   ConsoleReportScript.print_report(model, design, layout)

   То есть после:
   if not builder.build(model, design, layout):
       push_error("Не удалось построить Level Design Blockout.")
       return

   и до _build_player().

Отчёт печатается один раз при успешном построении Blockout.

Содержимое:
- стартовое пространство, Quest Location и точная позиция игрока;
- Places -> Subplaces -> LevelSpaces;
- геометрия LevelSpaces: центр и размер;
- все Transition: логические связи, тип, gate, route roles, физические стороны/смещения,
  ширина/высота проёма и вычисленные мировые координаты обоих портов;
- Anchors и их физические координаты/размеры/поворот;
- EventPlacements с Entity, Action, Space, Subplace, Anchor и физической позицией;
- Landmarks, Routes, Sequences и Design Constraints;
- диагностические сообщения LevelDesign и Spatial Layout validators;
- итоговые счётчики.

Отчёт строится из LevelDesignModel, QuestModel и Spatial Layout JSON, а не из мешей.

Проверка:
Архив проверен на целостность. GDScript не запускался в Godot Editor в этой среде.
После установки запусти gameplay/level_design_blockout.tscn через F6 и смотри Output.
