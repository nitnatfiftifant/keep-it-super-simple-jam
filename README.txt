ЭТАП 0 · Кооперативная отмена проверки

Состав пакета

abstract_level/analysis/cancellation_token.gd
  Новый потокобезопасный токен отмены на Mutex.

abstract_level/analysis/reachability_solver.gd
  Полный обновлённый файл. solve(), D01 sampling и расчёт метрик проверяют токен.

abstract_level/validation/level_validator.gd
  Полный обновлённый файл. Передаёт токен в solver, прерывает D01 и возвращает status=CANCELLED.

workbench/quest_workbench_cancellable.gd
workbench/quest_workbench_cancellable.tscn
  Адаптер Workbench. Оригинальный quest_workbench.gd не заменяется: новая сцена наследует исходную и подменяет скрипт корневого узла.

project.godot
  Та же конфигурация проекта, но главная сцена переключена на cancellable Workbench.

Тесты

tests/cancellation_regression_test.gd
 tests/cancellation_regression_test.tscn
  Проверяют отмену solver, validator и перебора в worker-потоке.

tests/d01_graph_reuse_test.gd
 tests/d01_graph_reuse_test.tscn
  Регрессионный тест предыдущего шага: сравнивает старый wrapper и расчёт из готового графа.

Установка

1. Распакуйте архив в корень проекта, сохранив структуру папок и объединив их с существующими.
2. Замените два существующих файла: reachability_solver.gd и level_validator.gd.
3. Добавьте остальные файлы из архива.
4. Замените project.godot файлом из архива, чтобы запуск проекта открывал cancellable Workbench.
   Альтернатива: не заменять project.godot, а вручную открыть workbench/quest_workbench_cancellable.tscn и запустить её через F6.
5. Для проверки отмены откройте tests/cancellation_regression_test.tscn и запустите через F6.
6. Для повторной проверки D01 откройте tests/d01_graph_reuse_test.tscn и запустите через F6.

Поведение

- Кнопка «Отмена» теперь передаёт потокобезопасный запрос непосредственно worker-потоку.
- BFS, генерация переходов, постобработка графа, D01 sampling и демо-маршрут периодически проверяют токен.
- Worker завершается самостоятельно при ближайшей проверке токена. Поток не принудительно убивается.
- Отменённая проверка получает статус CANCELLED и не считается ни успешной, ни ошибочной.
- При проверке набора отмена прерывает текущий сценарий, не переходя к следующему.

Ограничение проверки пакета

Архив и структура файлов проверены. В текущем окружении нет исполняемого Godot, поэтому GDScript-парсинг и запуск сцен здесь не подтверждены. Их нужно проверить в редакторе Godot.
