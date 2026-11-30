# tinyHadoop

Bash and Python Scripts for locally running [Hadoop](https://hadoop.apache.org) for educational purposes.

The Ecosystem will be running as a virtual machine based on [Rocky Linux OS](https://rockylinux.org).

## Versions of components
- VirtualBox **7.2**
- Rocky Linux **10.2**
- Apache Hadoop **3.5.0**
- Apache Spark **4.2.0**
- Apache Hive **4.2.1**
- Apache HBase **2.6.7**
- Apache Cassandra **5.0.9**
- Apache Kafka **4.3.1**
- Apache Flume **1.11.0**
- Python **3.14.7**

## Steps
### Step 1. Prepare VM
- Download the VirtualBox app [here](https://www.virtualbox.org/wiki/Downloads)
- Download the Rocky Linux image [here](https://www.rockylinux.org/download)
- Create a new virtual machine with Rocky Linux iso. See the example [here](https://docs.rockylinux.org/10/guides/virtualization/vbox-rocky).
- Now we need mount this repository to our VM.
  - First and the most important action:
    ```bash
    sudo dnf update
    sudo dnf install -y epel-release
    ```
  - (Extra settings). You can set the font size. Fir this do this steps:
    ```bash
    sudo dnf install -y nano
    sudo nano /etc/vconsole.conf
    ```
    Next change this settinыg:
    ```
    FONT=latarcyrheb-sun32
    ```
  - Go to VM and update or installnecessery packages:
    ```bash
    sudo dnf install -y gcc kernel-devel kernel-headers
    sudo dnf install -y make bzip2 perl dkms wget
    ```
  - Now we need to install Guest Additions:
    ```bash
    sudo dnf install -y gcc make perl bzip2 dkms kernel-headers
    sudo dnf install -y "kernel-devel-uname-r == $(uname -r)"
    rpm -q kernel-devel && uname -r
    sudo mkdir -p /mnt/cdrom
    sudo mount /dev/sr0 /mnt/cdrom
    ls /mnt/cdroml
    sudo /mnt/cdrom/VBoxLinuxAdditions.run --nox11
    sudo umount /mnt/cdrom
    sudo modprobe vboxsf
    sudo systemctl reboot
    ```
  - After reboot, check Guest Additions:
    ```bash
    lsmod | grep vbox
    ```
  - Then we need to mount our shared directory (with this repository) to VM. We can read about it [here](https://www.virtualbox.org/manual/ch04.html#sharedfolders).
  - At the end we need to add our user to the `vboxsf` group:
    ```bash
    sudo usermod -aG vboxsf $USER
    ```
- Profit! Now we can to run all scripts and docker containers from this repository.

### Step 2. Hadoop components installing
Run bash-script `install-hadoop-components.sh` to install Hadoop components in VM:
```bash
cd /mnt
./install-hadoop-components.sh
```
You may need to run it with `sudo` if you encounter permission issues.

### Step 3. Prepare HDFS
Run `prepare-hdfs.sh` to prepare HDFS:
```bash
cp /mnt/prepare-hdfs.sh ~/
chmod +x ~/prepare-hdfs.sh
sudo ./prepare-hdfs.sh
sudo reboot
```
After reboot, HDFS should be ready to use.
And check it with:
```bash
systemctl status hdfs yarn
su - hadoop
jps
```
If you encounter any issues starting YARN, run the script:
```bash
cd /mnt/misc/
./fix-yarn-ports.sh
```

### Step 4. Prepare Flume
Run `prepare-flume.sh` to install Apache Flume and generate test data:
```bash
cp /mnt/prepare-flume.sh ~/
chmod +x ~/prepare-flume.sh
sudo ./prepare-flume.sh
```
After the script finishes, switch to the `student` user and reload the environment variables (required to make the `flume-ng` command available):
```bash
su - student
source ~/.bashrc
```
Check that Flume is installed and accessible:
```bash
flume-ng version
```

### Step 5. Prepare Kafka
Run `prepare-kafka.sh` to install and prepare Apache Kafka for work:
```bash
cp /mnt/prepare-kafka.sh ~/
chmod +x ~/prepare-kafka.sh
sudo ./prepare-kafka.sh
```
After the script finishes, switch to the `student` user and reload the environment variables:
```bash
su - student
source ~/.bashrc
```

### Step 6. Prepare Cassandra
Run `prepare-cassandra.sh` to install and prepare Apache Cassandra for work:
```bash
cp /mnt/prepare-cassandra.sh ~/
chmod +x ~/prepare-cassandra.sh
sudo ./prepare-cassandra.sh
```
After the script finishes, switch to the `student` user and reload the environment variables:
```bash
su - student
source ~/.bashrc
```

### Step 7. Prepare HBase
Run `prepare-hbase.sh` to install and prepare Apache HBase for work:
```bash
cp /mnt/prepare-hbase.sh ~/
chmod +x ~/prepare-hbase.sh
sudo ./prepare-hbase.sh
```
After the script finishes, switch to the `student` user and reload the environment variables:
```bash
su - student
source ~/.bashrc
```

### Step 8. Prepare PySpark
Read `README_spark_ru.md` or english version (coming soon).

After this running, run PySpark shell:

```bash
su - student
source /opt/tinyhadoop-pyspark-console/student-env.sh
pyspark --master 'local[2]' --conf spark.ui.enabled=false
```

And we can check PySpark (run all this command separately in shell):

```python
from pathlib import Path

print(f"Spark {spark.version}, master: {sc.master}")

assert sc.parallelize([1, 2, 3], 2).map(lambda n: n * 2).collect() == [2, 4, 6]

data = (Path.home() / "pyspark/input").as_uri()
assert sc.textFile(data + "/rdd/text.txt").count() == 3

people = spark.read.parquet(data + "/batch/people.parquet")
assert people.count() == 3
people.show()

assert sc.textFile("hdfs://localhost:9000/user/student/pyspark/input/rdd/text.txt").count() == 3
```


## License

**MIT** — use it freely, keep the copyright notice.

## Author

Nikita Moroshkin

[![ORCID](https://img.shields.io/badge/ORCID-0009--0002--8787--2452-A6CE39?style=flat-square&logo=orcid&logoColor=white)](https://orcid.org/0009-0002-8787-2452)
[![eLibrary.RU](https://img.shields.io/badge/eLibrary.RU-1069953-1E90FF?style=flat-square&logo=data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCIgZmlsbD0id2hpdGUiPjxwYXRoIGQ9Ik0xMiAyQzYuNDggMiAyIDYuNDggMiAxMnM0LjQ4IDEwIDEwIDEwIDEwLTQuNDggMTAtMTBTMTcuNTIgMiAxMiAyem0xIDE1aC0ydi0yaDJ2MnptMC00aC0yVjdoMnY2eiIvPjwvc3ZnPg==&logoColor=white)](https://www.elibrary.ru/author_items.asp?authorid=1069953)
