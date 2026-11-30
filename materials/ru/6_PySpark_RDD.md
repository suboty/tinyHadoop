# Big Data
## Практическая работа №6
## Работа с RDD в Apache Spark

---

В этой работе вы прочитаете текст, построите частотный словарь, исследуете разделы RDD и обработаете пары ключ–значение. Используйте файлы `rdd/text.txt` и `rdd/kv1.txt`, подготовленные генератором.

## 1. Запуск PySpark

**1.1.** Под пользователем `student` выполните в Bash:

```bash
source /opt/tinyhadoop-pyspark-console/student-env.sh
ls -l ~/pyspark/input/rdd
pyspark --master 'local[2]' --conf spark.ui.enabled=false
```

**1.2.** В приглашении `>>>` проверьте Spark и Python-воркеры:

```python
from pathlib import Path

print(spark.version, sc.master)
assert sc.parallelize([1, 2], 2).map(lambda n: n * 2).collect() == [2, 4]

data = (Path.home() / "pyspark/input/rdd").as_uri()
lines = sc.textFile(data + "/text.txt")
assert lines.count() == 3
print(lines.take(2))
```

Опция `local[2]` даёт Spark два локальных потока. URI `file:` явно указывает на локальную файловую систему даже тогда, когда в Hadoop по умолчанию выбран HDFS.

## 2. Частотный словарь

**2.1.** Приведите слова к нижнему регистру, отбросьте знаки препинания и посчитайте частоты:

```python
import re
from operator import add

words = lines.flatMap(lambda line: re.findall(r"[a-z]+", line.lower()))
counts = words.map(lambda word: (word, 1)).reduceByKey(add)
top = counts.takeOrdered(3, key=lambda pair: (-pair[1], pair[0]))
print(top)
assert top == [("alice", 3), ("rabbit", 3), ("the", 2)]
```

**2.2.** Отберите строки с `rabbit` и сохраните их. `filter` описывает преобразование, а `count` и `saveAsTextFile` запускают вычисление. Spark записывает результат в новый каталог с файлами `part-*`.

```python
from tempfile import mkdtemp

results = Path(mkdtemp(prefix="rdd-", dir=str(Path.home() / "pyspark")))
rabbit_lines = lines.filter(lambda line: "rabbit" in line.lower())
assert rabbit_lines.count() == 3
rabbit_lines.saveAsTextFile((results / "rabbit").as_uri())
print(results / "rabbit")
```

## 3. Работа с разделами

**3.1.** Создайте RDD с четырьмя разделами. Сравните размеры разделов после `coalesce` и `repartition`:

```python
def partition_size(index, rows):
    yield (index, sum(1 for _ in rows))

numbers = sc.parallelize(range(1, 13), 4)
for dataset in (numbers, numbers.coalesce(2), numbers.repartition(4)):
    sizes = dataset.mapPartitionsWithIndex(partition_size).collect()
    print(dataset.getNumPartitions(), sizes)
    assert sum(size for _, size in sizes) == 12
```

В интерактивной оболочке завершайте определение функции и цикл пустой строкой. Ожидаемое число разделов — 4, 2 и 4. `coalesce(2)` объединяет существующие разделы без shuffle по умолчанию, а `repartition(4)` перераспределяет записи через shuffle.

## 4. Парные RDD

**4.1.** Прочитайте `kv1.txt`. Разделитель между цветом и числом — табуляция.

```python
fields = sc.textFile(data + "/kv1.txt").map(lambda line: line.split("\t"))
pairs = fields.map(lambda pair: (pair[0], int(pair[1])))
totals = pairs.reduceByKey(add)
assert dict(totals.collect()) == {"red": 6, "blue": 4}
print(sorted(totals.collect()))
```

**4.2.** Сгруппируйте исходные значения по цветам. Объедините суммы с другим парным RDD по ключу:

```python
grouped = pairs.groupByKey().mapValues(sorted)
assert dict(grouped.collect()) == {"red": [2, 4], "blue": [1, 3]}

labels = sc.parallelize([("red", "красный"), ("blue", "синий")])
joined = totals.join(labels)
print(sorted(joined.collect()))
```

При вычислении суммы `reduceByKey` может объединять значения внутри раздела до пересылки. `groupByKey` возвращает все исходные значения для каждого ключа.

## 5. Самостоятельное задание

1. Найдите минимальное и максимальное значение каждого цвета. Посчитайте число уникальных слов в `text.txt`.
2. Сохраните частотный словарь в отдельный подкаталог `results` через `saveAsTextFile`. Проверьте результат командой `cat` по файлам `part-*`.
3. Если подготовка выполнялась с `--hdfs`, выйдите через `exit()` и в Bash выполните:

```bash
export LAB_HDFS="$(hdfs getconf -confKey fs.defaultFS)"
hdfs dfs -ls /user/student/pyspark/input/rdd
pyspark --master 'local[2]' --conf spark.ui.enabled=false
```

В PySpark сравните число строк с локальным результатом:

```python
import os

uri = os.environ["LAB_HDFS"].rstrip("/") + "/user/student/pyspark/input/rdd/text.txt"
assert sc.textFile(uri).count() == 3
```
