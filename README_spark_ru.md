# Подготовка консольного стенда PySpark

Положите оба скрипта:
- `prepare-pyspark.sh`
- `generate-pyspark-data.py`

в один каталог на ВМ. 

Подготовка запускается от администратора, а Spark и генератор выполняются от имени `student`.

## Rocky Linux

На подготовленной ВМ tinyHadoop выполните:

```bash
sudo bash ./prepare-pyspark.sh --hdfs
```

Если высветится ошибка, которая содержит строку:

```
... Name node is in safe mode ...
```

То нужно вывести `Namenode` из режима `safemode` через пользователя `hadoop`:

```bash
su - hadoop
hdfs dfsadmin -safemode leave
su - student
```

При отсутствии готового Spark скрипт скачает сборку Spark 4.2.0 для Hadoop 3 и установит её. Если потребуется, он установит Java 21 и Python 3.14. Spark из закрытого домашнего каталога копируется в `/opt/tinyhadoop-pyspark-console/spark`.

Для `--hdfs` предварительно запустите HDFS и проверьте доступность `/user/student`. На Rocky Linux этим занимается скрипт `prepare-hdfs.sh`. Для занятий с локальными файлами запустите подготовку без `--hdfs`.

## Готовая CentOS

Для старого стенда используйте уже установленный Spark и совместимые Java и Python. Если они лежат в нестандартных каталогах, передайте явные пути:

```bash
sudo bash ./prepare-pyspark.sh \
  --spark-home /opt/spark \
  --java-home /usr/lib/jvm/java-11-openjdk \
  --python /usr/bin/python3.8 \
  --hdfs
```

Пути в примере замените на фактические. Пример соответствует сочетанию Spark 3.1.x, Java 11 и Python 3.8. При установленном HDFS на CentOS скрипт использует его настройку из профиля `student`.

## Проверка под student

```bash
su - student
source /opt/tinyhadoop-pyspark-console/student-env.sh
pyspark --master 'local[2]' --conf spark.ui.enabled=false
```

В оболочке:

```python
from pathlib import Path

print(spark.version)
data = (Path.home() / "pyspark/input").as_uri()
sc.textFile(data + "/rdd/text.txt").count()
spark.read.parquet(data + "/batch/people.parquet").show()
```

Число строк в контрольном тексте - 3. В Parquet - три записи, включая одну с пустым возрастом.

## Состав данных

| Каталог | Содержимое |
| - | - |
| `~/pyspark/input/rdd/` | Текст для частотного словаря и пары ключ–значение с повторяющимися ключами |
| `~/pyspark/input/batch/` | Авторы, посты, телефоны, координаты, люди и продажи в CSV, JSON, XML и Parquet |
| `~/pyspark/input/stream/batches/` | Два готовых JSON-файла. Пять событий, включая одно с более ранним временем во втором файле |
| `~/pyspark/input/stream/incoming/` | Пустой каталог для Structured Streaming. На занятии файлы подаются сюда по одному |

Для учебных соединений у одного автора несколько телефонов, у другого нет известной модели, у одного автора нет постов, у части постов нет координат. Генератор использует фиксированные значения и время события. Имена файлов, созданных Spark внутри каталога Parquet, могут меняться.

После успешной генерации повторный запуск использует существующий каталог. Для отдельного набора запустите генератор из оболочки Bash под `student`:

```bash
spark-submit --master 'local[2]' --conf spark.ui.enabled=false \
  /opt/tinyhadoop-pyspark-console/generate-pyspark-data.py \
  "$HOME/pyspark/new-input"
```

Если указан `--hdfs`, папки `rdd` и `batch` появятся в `/user/student/pyspark/input`. Потоковые файлы подаются с локального диска.
