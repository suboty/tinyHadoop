# Big Data
## Практическая работа №8
## Потоковая обработка в Apache Spark

---

В этой работе вы подадите два готовых файла по очереди в Structured Streaming. Затем проверите накопительный счётчик, окна времени события и продолжение обработки из контрольной точки. Для занятия достаточно двух терминалов.

## 1. Подготовка рабочего каталога

**1.1.** В первом терминале под пользователем `student` выполните:

```bash
source /opt/tinyhadoop-pyspark-console/student-env.sh
export LAB_STREAM="$(mktemp -d "$HOME/pyspark/stream-XXXXXX")"
mkdir -p "$LAB_STREAM/incoming" "$LAB_STREAM/staging"
cp "$HOME"/pyspark/input/stream/batches/batch-{01,02}.json "$LAB_STREAM/staging/"
printf '%s\n' "$LAB_STREAM"
wc -l "$LAB_STREAM"/staging/*.json
cd "$LAB_STREAM"
```

В первом файле три строки, во втором две. Каждая строка содержит JSON-объект с полями `post_id`, `author_id`, `title` и `event_time`.

**1.2.** Во втором терминале запишите напечатанный путь в переменную `LAB_STREAM`. Этот терминал будет подавать файлы. Перемещайте только готовые файлы из `staging` в `incoming`. Оба каталога находятся на одной файловой системе, поэтому Spark увидит уже полностью записанный файл.

## 2. Программа Structured Streaming

**2.1.** В первом терминале создайте `stream_posts.py`. Можно скопировать блок целиком в Bash:

```bash
cat > stream_posts.py <<'PY'
import argparse
from pathlib import Path

from pyspark.sql import SparkSession, functions as F

parser = argparse.ArgumentParser()
parser.add_argument("directory", type=Path)
parser.add_argument("mode", choices=["rows", "authors", "windows", "sliding"])
args = parser.parse_args()
root = args.directory.resolve()

spark = (
    SparkSession.builder.appName("PySparkPostStream")
    .config("spark.sql.shuffle.partitions", "2")
    .config("spark.sql.session.timeZone", "UTC")
    .getOrCreate()
)
spark.sparkContext.setLogLevel("WARN")

events = (
    spark.readStream
    .schema("post_id INT, author_id INT, title STRING, event_time TIMESTAMP")
    .option("timestampFormat", "yyyy-MM-dd HH:mm:ss")
    .option("maxFilesPerTrigger", 1)
    .json((root / "incoming").as_uri())
)
print("isStreaming:", events.isStreaming, flush=True)

if args.mode == "rows":
    result = events.select(
        "author_id", F.substring("title", 1, 10).alias("short_title"), "event_time"
    )
    output_mode = "append"
elif args.mode == "authors":
    result = events.groupBy("author_id").count().orderBy(F.desc("count"), "author_id")
    output_mode = "complete"
else:
    slide = "5 seconds" if args.mode == "sliding" else "10 seconds"
    result = events.groupBy(F.window("event_time", "10 seconds", slide)).count()
    output_mode = "complete"

query = (
    result.writeStream.format("console")
    .option("truncate", False)
    .option("checkpointLocation", (root / ("checkpoint-" + args.mode)).as_uri())
    .outputMode(output_mode)
    .trigger(processingTime="2 seconds")
    .start()
)
try:
    query.awaitTermination()
finally:
    query.stop()
    spark.stop()
PY
```

## 3. Накопительный счётчик

**3.1.** В первом терминале запустите приложение:

```bash
spark-submit --master 'local[2]' --conf spark.ui.enabled=false stream_posts.py "$LAB_STREAM" authors
```

**3.2.** Во втором терминале подайте первый файл. Убедитесь, что `LAB_STREAM` содержит путь из шага 1.1.

```bash
mv "$LAB_STREAM/staging/batch-01.json" "$LAB_STREAM/incoming/"
```

Дождитесь таблицы `1 → 2`, `2 → 1` в первом терминале. Затем подайте второй файл:

```bash
mv "$LAB_STREAM/staging/batch-02.json" "$LAB_STREAM/incoming/"
```

Итоговая таблица — `1 → 2`, `2 → 2`, `3 → 1`. Режим `complete` печатает всю текущую таблицу счётчиков. Остановите приложение через **Ctrl+C**.

## 4. Строки и окна времени события

**4.1.** В первом терминале запустите тот же скрипт с режимом `rows`. Оба файла оставьте в `incoming`.

```bash
spark-submit --master 'local[2]' --conf spark.ui.enabled=false stream_posts.py "$LAB_STREAM" rows
```

В режиме `append` Spark выведет пять строк суммарно. Время события и первые десять символов заголовка берутся из входного JSON. Остановите приложение через **Ctrl+C**.

**4.2.** Запустите режим `windows`:

```bash
spark-submit --master 'local[2]' --conf spark.ui.enabled=false stream_posts.py "$LAB_STREAM" windows
```

После обоих файлов ожидаются два окна UTC:

| Интервал | Число событий |
|---|---:|
| `[12:00:00, 12:00:10)` | 4 |
| `[12:00:10, 12:00:20)` | 1 |

Триггер в две секунды задаёт интервал запуска микропакетов. Границы окна определяются полем `event_time`. Событие со временем `12:00:03` из второго файла увеличивает счётчик первого окна. После проверки остановите запрос.

## 5. Самостоятельное задание

**5.1.** Запустите режим `sliding` с теми же двумя файлами. Объясните, почему событие `12:00:06` попадает в два окна. Сверьте интервалы с выводом.

**5.2.** Остановите `sliding` и повторите запуск `authors` в том же каталоге. После запуска во втором терминале добавьте новое событие:

```bash
cat > "$LAB_STREAM/staging/batch-03.json" <<'JSON'
{"post_id":106,"author_id":2,"title":"Checkpoint test","event_time":"2026-01-01 12:00:25"}
JSON
mv "$LAB_STREAM/staging/batch-03.json" "$LAB_STREAM/incoming/"
```

Ожидаемый результат — `2 → 3`, `1 → 2`, `3 → 1`. Запрос продолжает работу из `checkpoint-authors`, поэтому уже учтённые файлы повторно не увеличивают счётчики. Остановите запрос через **Ctrl+C**. Для нового прохождения начните с шага 1.1 и нового рабочего каталога.
