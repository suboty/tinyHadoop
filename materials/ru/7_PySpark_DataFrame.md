# Big Data
## Практическая работа №7
## Работа с DataFrame и Spark SQL

---

В этой работе вы прочитаете CSV, JSON, XML и Parquet, соберёте отчёт по авторам и постам и обработаете продажи через DataFrame и Spark SQL. Все исходные файлы лежат в `~/pyspark/input/batch`.

## 1. Чтение CSV, JSON и Parquet

**1.1.** Под пользователем `student` выполните в Bash:

```bash
source /opt/tinyhadoop-pyspark-console/student-env.sh
ls -l ~/pyspark/input/batch
pyspark --master 'local[2]' --conf spark.ui.enabled=false --conf spark.sql.shuffle.partitions=4
```

**1.2.** В PySpark сравните схемы. В `people.csv` используется точка с запятой, в `authors.csv` и `posts.csv` — запятая.

```python
from pathlib import Path
from pyspark.sql import functions as F

data = (Path.home() / "pyspark/input/batch").as_uri()
people_csv = (
    spark.read.option("header", True).option("sep", ";")
    .schema("name STRING, age INT, job STRING")
    .csv(data + "/people.csv")
)
people_json = spark.read.json(data + "/people.json")
people_parquet = spark.read.parquet(data + "/people.parquet")

for frame in (people_csv, people_json, people_parquet):
    frame.printSchema()
    assert frame.count() == 3

people_parquet.orderBy("name").show()
assert people_csv.filter(F.col("age").isNull()).count() == 1
```

Проверьте, какой тип Spark вывел для возраста в JSON и какой тип сохранился в Parquet.

## 2. Соединение авторов, постов, телефонов и координат

**2.1.** Прочитайте таблицы с явными схемами. В CSV авторов и постов первичный ключ называется `id`. Переименуйте его перед соединением. Файл телефонов содержит единый многострочный JSON-массив.

```python
authors = (
    spark.read.option("header", True)
    .schema("id INT, first_name STRING, last_name STRING, age INT")
    .csv(data + "/authors.csv")
    .withColumnRenamed("id", "author_id")
)
posts = (
    spark.read.option("header", True)
    .schema("id INT, author_id INT, title STRING")
    .csv(data + "/posts.csv")
    .withColumnRenamed("id", "post_id")
)
phones = (
    spark.read.option("multiLine", True)
    .schema("author_id INT, phone_model STRING")
    .json(data + "/author_phone.json")
)
assert (authors.count(), posts.count(), phones.count()) == (4, 5, 4)
```

**2.2.** Разберите небольшой XML стандартным модулем Python и создайте DataFrame. После определения функции в оболочке введите пустую строку.

```python
from xml.etree import ElementTree as ET

def parse_locations(xml):
    for record in ET.fromstring(xml).iter("record"):
        lat, lon = record.findtext("location").split(",")
        yield (int(record.findtext("post_id")), float(lat), float(lon))

xml_rows = sc.wholeTextFiles(data + "/post_records.xml").values()
locations = spark.createDataFrame(
    xml_rows.flatMap(parse_locations),
    "post_id INT, latitude DOUBLE, longitude DOUBLE",
)
assert locations.count() == 3
```

**2.3.** Соберите список телефонов для каждого автора до соединения. Так у автора с двумя телефонами каждый пост останется одной строкой.

```python
phones_by_author = (
    phones.withColumn("phone_model", F.trim("phone_model"))
    .filter(F.col("phone_model") != "")
    .groupBy("author_id")
    .agg(F.concat_ws(", ", F.sort_array(F.collect_set("phone_model"))).alias("phones"))
)
report = (
    posts.join(authors, "author_id")
    .join(phones_by_author, "author_id", "left")
    .join(locations, "post_id", "left")
    .fillna({"phones": "Unknown"})
    .select(
        "post_id", "author_id", "title",
        F.concat_ws(" ", "first_name", "last_name").alias("author"),
        "phones", "latitude", "longitude",
    )
)
report.orderBy("post_id").show(truncate=False)
assert report.count() == 5
assert report.filter(F.col("latitude").isNull()).count() == 2
```

У Анны отображаются `Nokia, Pixel`. У постов 104 и 105 координаты равны `NULL`. Телефоны относятся к автору, поэтому вывод показывает известные модели автора.

## 3. Spark SQL и запись результата

**3.1.** Создайте временные представления и посчитайте число постов, включая автора без публикаций:

```python
authors.createOrReplaceTempView("authors")
report.createOrReplaceTempView("post_report")
activity = spark.sql("""
    select a.author_id, a.first_name, count(p.post_id) as posts_count
    from authors a
    left join post_report p on a.author_id = p.author_id
    group by a.author_id, a.first_name
    order by posts_count desc, a.author_id
""")
activity.show()
assert [(r.author_id, r.posts_count) for r in activity.collect()] == [
    (1, 2), (2, 2), (3, 1), (4, 0)
]
```

**3.2.** Сохраните отчёт в Parquet и прочитайте его повторно:

```python
from tempfile import mkdtemp

results = Path(mkdtemp(prefix="batch-", dir=str(Path.home() / "pyspark")))
target = (results / "report.parquet").as_uri()
report.write.parquet(target)
saved = spark.read.parquet(target)
assert saved.count() == 5
print(results)
```

## 4. Агрегация продаж

**4.1.** Прочитайте `sales.csv` с явной схемой. Вычислите выручку и сравните её с учебной квотой 50 000.

```python
sales = (
    spark.read.option("header", True).option("sep", ";")
    .schema("Country STRING, ItemType STRING, UnitsSold INT, UnitPrice DECIMAL(10,2)")
    .csv(data + "/sales.csv")
)
assert sales.count() == 90

revenue = (
    sales.groupBy("Country", "ItemType")
    .agg(F.sum(F.col("UnitsSold") * F.col("UnitPrice")).alias("Sales_Revenue"))
    .withColumn("Quota_Met", F.col("Sales_Revenue") >= 50000)
)
assert revenue.count() == 9
assert revenue.filter(F.col("Quota_Met")).count() == 3
revenue.orderBy("Country", "ItemType").show(truncate=False)
```

## 5. Самостоятельное задание

1. Через DataFrame API и Spark SQL выведите авторов без известных моделей телефона. Ожидаются Борис и Вера. Используйте левое соединение с `phones_by_author`.
2. Через Spark SQL повторите расчёт выручки и квоты. Временное представление создайте из `sales`. Сопоставьте результат с DataFrame.
3. Сохраните отчёт также в CSV с заголовком. Сравните схему после повторного чтения CSV без вывода типов со схемой Parquet.
