#!/bin/bash
set -euo pipefail

info() { printf '[INFO] %s\n' "$*"; }
fail() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'HELP'
Usage: sudo bash prepare-pyspark.sh [--spark-home DIR] [--java-home DIR]
                                   [--python COMMAND] [--hdfs]

Rocky Linux: use tinyHadoop Spark or install Spark 4.2.0 and missing dependencies.
CentOS: reuse the existing Spark, Java and compatible Python from the VM.
--hdfs: also copy the generated batch and RDD data into /user/student/pyspark/input.
HELP
}

spark_src='' java_home='' python_bin='' use_hdfs=0
while (( $# )); do
    case "$1" in
        --help|-h) usage; exit 0 ;;
        --hdfs) use_hdfs=1; shift ;;
        --spark-home|--java-home|--python)
            (( $# >= 2 )) || fail "Missing argument for $1."
            case "$1" in
                --spark-home) spark_src=$2 ;;
                --java-home) java_home=$2 ;;
                --python) python_bin=$2 ;;
            esac
            shift 2 ;;
        *) fail "Unknown option: $1." ;;
    esac
done

(( EUID == 0 )) || fail 'Run with sudo.'
student_home=$(getent passwd student | cut -d: -f6)
[[ -n "$student_home" ]] || fail 'Create student first (prepare-hdfs.sh on tinyHadoop).'
kit=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
[[ -f "$kit/generate-pyspark-data.py" ]] || fail 'Keep the Python generator next to this script.'
. /etc/os-release
base=/opt/tinyhadoop-pyspark-console
[[ ! -L "$base" ]] || fail "Unexpected symlink: $base."
install -d -m 0755 "$base"

student() {
    runuser -u student -- env HOME="$student_home" USER=student LOGNAME=student \
        bash -c 'cd "$HOME" && exec "$@"' _ "$@"
}

tmp=$(mktemp -d "$base/.setup.XXXXXXXX")
chmod 0755 "$tmp"
trap 'rm -rf -- "$tmp"' EXIT

version=4.2.0
if [[ -z "$spark_src" ]]; then
    for candidate in "${SPARK_HOME:-/nonexistent}" "/opt/tinyhadoop-pyspark/spark" \
        "$base/spark" "$student_home/tinyHadoop/spark" \
        "${SUDO_USER:+/home/$SUDO_USER/tinyHadoop/spark}" /root/tinyHadoop/spark /opt/spark; do
        if [[ -x "$candidate/bin/spark-submit" ]]; then
            spark_src=$candidate
            break
        fi
    done
fi

if [[ "$ID" == rocky ]]; then
    packages=()
    if [[ -z "$python_bin" ]] && ! command -v python3.14 >/dev/null; then packages+=(python3.14); fi
    if [[ -z "$java_home" ]] && ! compgen -G '/usr/lib/jvm/java-21-openjdk*/bin/java' >/dev/null; then
        packages+=(java-21-openjdk)
    fi
    if [[ -z "$spark_src" ]]; then
        for tool in curl tar gzip; do
            if ! command -v "$tool" >/dev/null; then packages+=("$tool"); fi
        done
    fi
    if (( ${#packages[@]} )); then dnf install -y "${packages[@]}"; fi
    if [[ -z "$java_home" ]]; then
        for java_path in /usr/lib/jvm/java-21-openjdk*/bin/java; do
            if [[ -x "$java_path" ]]; then
                java_home=${java_path%/bin/java}
                break
            fi
        done
    fi
fi

if [[ -z "$spark_src" ]]; then
    [[ "$ID" == rocky ]] || fail 'Pass the existing Spark directory with --spark-home.'
    archive="spark-$version-bin-hadoop3.tgz"
    downloaded=0
    for mirror in https://dlcdn.apache.org/spark https://archive.apache.org/dist/spark; do
        if curl -fSL --retry 2 --connect-timeout 15 --max-time 900 \
                "$mirror/spark-$version/$archive" -o "$tmp/$archive" &&
           curl -fSL --retry 2 --connect-timeout 15 --max-time 90 \
                "$mirror/spark-$version/$archive.sha512" -o "$tmp/$archive.sha512"; then
            downloaded=1
            break
        fi
    done
    (( downloaded )) || fail "Could not download $archive and its SHA-512 digest."
    expected=$(awk 'NR == 1 {print $1}' "$tmp/$archive.sha512")
    actual=$(sha512sum "$tmp/$archive")
    [[ ${expected,,} == "${actual%% *}" ]] || fail 'Spark archive SHA-512 mismatch.'
    tar -xzf "$tmp/$archive" -C "$tmp"
    spark_src="$tmp/spark-$version-bin-hadoop3"
fi

spark_src=$(readlink -f -- "$spark_src")
[[ -x "$spark_src/bin/pyspark" && -x "$spark_src/bin/spark-submit" ]] ||
    fail "Spark launchers missing in $spark_src."
if [[ "$spark_src" == "$tmp/"* ]] || ! student test -x "$spark_src/bin/pyspark"; then
    [[ ! -e "$base/spark" ]] || fail "A Spark distribution already exists at $base/spark."
    if [[ "$spark_src" != "$tmp/"* ]]; then
        cp -a -- "$spark_src" "$tmp/spark-copy"
        spark_src="$tmp/spark-copy"
    fi
    chmod -R a+rX "$spark_src"
    mv -T -- "$spark_src" "$base/spark"
    spark_src="$base/spark"
fi

if [[ -z "$java_home" ]]; then
    java_path=$(command -v java) || fail 'Java is missing. Use --java-home.'
    java_home=$(dirname "$(dirname "$(readlink -f "$java_path")")")
fi
java_home=$(readlink -f -- "$java_home")
student test -x "$java_home/bin/java" || fail "Java unavailable to student: $java_home."

spark_info=$(student env JAVA_HOME="$java_home" SPARK_HOME="$spark_src" \
    "$spark_src/bin/spark-submit" --version 2>&1) || fail "$spark_info"
spark_version=$(sed -nE 's/.*[[:space:]]version ([0-9]+\.[0-9]+\.[0-9]+[^[:space:]]*)[[:space:]]*$/\1/p' <<< "$spark_info" | head -1)
[[ -n "$spark_version" ]] || fail "Could not determine Spark version: $spark_info"
if [[ -z "$python_bin" ]]; then
    case "$spark_version" in
        3.0.*|3.1.*) python_bin=python3.8 ;;
        4.2.*) python_bin=python3.14 ;;
        *) python_bin=python3 ;;
    esac
fi
if [[ "$python_bin" == */* ]]; then python_bin=$(realpath -s -- "$python_bin"); fi
python_bin=$(student bash -c 'command -v "$1"' _ "$python_bin") ||
    fail 'Compatible Python missing. Use --python to select the VM interpreter.'
student "$python_bin" -c 'import sys; assert sys.version_info.major == 3; print(sys.version)'
info "Spark $spark_version at $spark_src."

env_file="$base/student-env.sh"
{
    printf 'export SPARK_HOME=%q\n' "$spark_src"
    printf 'export JAVA_HOME=%q\n' "$java_home"
    printf 'export PYSPARK_PYTHON=%q\n' "$python_bin"
    cat <<'ENV'
unset PYSPARK_DRIVER_PYTHON PYSPARK_DRIVER_PYTHON_OPTS
export PATH="$SPARK_HOME/bin:$PATH"
export SPARK_LOCAL_IP=127.0.0.1
ENV
    for hadoop in /home/hadoop/hadoop "${HADOOP_HOME:-/nonexistent}" /opt/hadoop /usr/local/hadoop; do
        if [[ -x "$hadoop/bin/hdfs" ]]; then
            conf="${HADOOP_CONF_DIR:-$hadoop/etc/hadoop}"
            if [[ -r "$conf/core-site.xml" ]]; then
                printf 'export HADOOP_HOME=%q\n' "$hadoop"
                printf 'export HADOOP_CONF_DIR=%q\n' "$conf"
                printf 'export PATH="$HADOOP_HOME/bin:$PATH"\n'
                break
            fi
        fi
    done
} > "$tmp/student-env.sh"

install -m 0644 "$kit/generate-pyspark-data.py" "$base/generate-pyspark-data.py"
student mkdir -p "$student_home/pyspark"
data="$student_home/pyspark/input"
if ! student test -e "$data"; then
    info 'Generating the local lab data.'
    student bash -c '
        . "$1"
        exec spark-submit --master "local[2]" --conf spark.ui.enabled=false \
            --conf spark.sql.shuffle.partitions=4 "$2" "$3"
    ' _ "$tmp/student-env.sh" "$base/generate-pyspark-data.py" "$data"
else
    info "Using existing data at $data."
    for required in rdd/text.txt rdd/kv1.txt batch/authors.csv batch/posts.csv batch/people.csv \
        batch/people.json batch/people.parquet/_SUCCESS batch/sales.csv batch/author_phone.json \
        batch/post_records.xml stream/batches/batch-01.json stream/batches/batch-02.json; do
        student test -f "$data/$required" || fail "Incomplete existing data: $data/$required."
    done
    student mkdir -p "$data/stream/incoming"
fi

install -m 0644 "$tmp/student-env.sh" "$env_file"
student bash -c '
    line=". /opt/tinyhadoop-pyspark-console/student-env.sh"
    grep -Fxq "$line" "$HOME/.bashrc" 2>/dev/null || printf "\n%s\n" "$line" >> "$HOME/.bashrc"
'

if (( use_hdfs )); then
    run_hdfs() {
        student bash -ic 'source "$1"; shift; exec hdfs "$@"' _ "$env_file" "$@"
    }
    fs=$(run_hdfs getconf -confKey fs.defaultFS)
    [[ "$fs" == hdfs://* ]] || fail "HDFS is not configured: $fs."
    remote=/user/student/pyspark/input
    run_hdfs dfs -mkdir -p "$remote"
    for section in rdd batch; do
        if ! run_hdfs dfs -test -e "$remote/$section"; then
            run_hdfs dfs -put "$data/$section" "$remote/"
        fi
    done
    info "HDFS data: $fs$remote."
fi

info "Local data: $data."
info "As student: source $env_file"
info "Run: pyspark --master 'local[2]' --conf spark.ui.enabled=false"
