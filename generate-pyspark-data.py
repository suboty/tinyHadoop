import argparse
import csv
import json
from datetime import datetime, timedelta
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.etree import ElementTree as ET

from pyspark.sql import SparkSession


def write_csv(path, header, rows, delimiter=","):
    with path.open("w", encoding="utf-8", newline="") as output:
        writer = csv.writer(output, delimiter=delimiter, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def write_json_lines(path, records):
    with path.open("w", encoding="utf-8") as output:
        for record in records:
            output.write(json.dumps(record, ensure_ascii=False, sort_keys=True) + "\n")


def generate(root, spark):
    rdd, batch, stream = (root / name for name in ("rdd", "batch", "stream"))
    for directory in (rdd, batch, stream / "batches", stream / "incoming"):
        directory.mkdir(parents=True)

    (rdd / "text.txt").write_text(
        "Alice saw a white rabbit.\nThe rabbit ran past Alice.\n"
        "Alice followed the rabbit.\n", encoding="utf-8",
    )
    (rdd / "kv1.txt").write_text("red\t2\nblue\t3\nred\t4\nblue\t1\n", encoding="utf-8")
    authors = [
        (1, "Anna", "Ivanova", 20), (2, "Boris", "Petrov", 24),
        (3, "Vera", "Orlova", 22), (4, "Igor", "Sidorov", 27),
    ]
    posts = [
        (101, 1, "First steps in Spark"), (102, 1, "HDFS notes"),
        (103, 2, "Joining tables"), (104, 3, "Streaming preview"),
        (105, 2, "Windowing, in practice"),
    ]
    write_csv(batch / "authors.csv", ("id", "first_name", "last_name", "age"), authors)
    write_csv(batch / "posts.csv", ("id", "author_id", "title"), posts)
    phones = [
        {"author_id": 1, "phone_model": "Pixel"},
        {"author_id": 1, "phone_model": "Nokia"},
        {"author_id": 2, "phone_model": ""},
        {"author_id": 4, "phone_model": "Galaxy"},
    ]
    (batch / "author_phone.json").write_text(
        json.dumps(phones, ensure_ascii=False, indent=2) + "\n", encoding="utf-8",
    )
    locations = ET.Element("records")
    for post_id, coordinates in [(101, "55.75,37.62"), (102, "59.93,30.31"), (103, "56.84,60.61")]:
        record = ET.SubElement(locations, "record")
        ET.SubElement(record, "post_id").text = str(post_id)
        ET.SubElement(record, "location").text = coordinates
    ET.ElementTree(locations).write(str(batch / "post_records.xml"), encoding="utf-8", xml_declaration=True)

    people = [("Michael", None, "Engineer"), ("Andy", 30, "Analyst"), ("Justin", 19, "Clerk")]
    write_json_lines(batch / "people.json", (
        {"name": name, "age": age, "job": job} for name, age, job in people
    ))
    write_csv(batch / "people.csv", ("name", "age", "job"), people, ";")
    spark.createDataFrame(people, "name STRING, age INT, job STRING").coalesce(1).write.parquet(
        (batch / "people.parquet").as_uri()
    )

    countries = ("France", "Germany", "Kazakhstan")
    products = ("Vegetables", "Cereal", "Office Supplies")
    write_csv(batch / "sales.csv", ("Country", "ItemType", "UnitsSold", "UnitPrice"), (
        (country, product, 100 + 25 * i + 10 * j + 7 * day, ("12.50", "25.00", "82.75")[j])
        for i, country in enumerate(countries)
        for j, product in enumerate(products)
        for day in range(10)
    ), ";")

    base = datetime(2026, 1, 1, 12)
    events = [
        {"post_id": post_id, "author_id": author_id, "title": title,
         "event_time": (base + timedelta(seconds=second)).strftime("%Y-%m-%d %H:%M:%S")}
        for (post_id, author_id, title), second in zip(posts, (1, 6, 7, 12, 3))
    ]
    write_json_lines(stream / "batches" / "batch-01.json", events[:3])
    write_json_lines(stream / "batches" / "batch-02.json", events[3:])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="new, nonexisting output directory")
    args = parser.parse_args()
    directory = args.directory.resolve()
    if directory.exists():
        parser.error(f"output directory already exists: {directory}")
    directory.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=".pyspark-data-", dir=str(directory.parent)) as temporary:
        dataset = Path(temporary) / "data"
        spark = SparkSession.builder.appName("Generate PySpark lab data").getOrCreate()
        try:
            spark.sparkContext.setLogLevel("WARN")
            assert spark.sparkContext.parallelize([1, 2], 2).map(lambda n: n + 1).collect() == [2, 3]
            generate(dataset, spark)
        finally:
            spark.stop()
        dataset.rename(directory)
    print(f"PySpark data: {directory}")


if __name__ == "__main__":
    main()
