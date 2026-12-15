New-Item -ItemType Directory -Force -Path "tka-advanced-docker\nginx", "tka-advanced-docker\web" | Out-Null
Set-Location "tka-advanced-docker"

@"
flask==3.0.3
redis==5.0.4
psycopg2-binary==2.9.9
"@ | Set-Content -Encoding UTF8 "web\requirements.txt"

@"
import os
import time
import redis
import psycopg2
from flask import Flask, request, jsonify

app = Flask(__name__)

redis_client = redis.Redis(
    host=os.getenv('REDIS_HOST', 'redis'),
    port=6379,
    decode_responses=True
)

def get_db_connection():
    retries = 5
    while retries > 0:
        try:
            conn = psycopg2.connect(
                host=os.getenv('DB_HOST', 'db'),
                database=os.getenv('DB_NAME', 'appdb'),
                user=os.getenv('DB_USER', 'ayu'),
                password=os.getenv('DB_PASS', 'rahasia123')
            )
            return conn
        except psycopg2.OperationalError:
            retries -= 1
            time.sleep(2)
    raise Exception("Gagal terhubung ke Database PostgreSQL")

def init_db():
    conn = get_db_connection()
    cur = conn.cursor()
    cur.execute('''
        CREATE TABLE IF NOT EXISTS catatan (
            id SERIAL PRIMARY KEY,
            nama VARCHAR(100) NOT NULL,
            pesan TEXT NOT NULL
        );
    ''')
    conn.commit()
    cur.close()
    conn.close()

@app.route('/')
def index():
    try:
        visits = redis_client.incr('jumlah_kunjungan')
        redis_status = "Terhubung (Aktif)"
    except Exception as e:
        visits = "N/A"
        redis_status = f"Error: {str(e)}"

    conn = get_db_connection()
    cur = conn.cursor()
    cur.execute('SELECT id, nama, pesan FROM catatan ORDER BY id DESC;')
    rows = cur.fetchall()
    cur.close()
    conn.close()

    return jsonify({
        "mahasiswa": "Ayu Sartika",
        "status_aplikasi": "Berjalan di balik Nginx Reverse Proxy",
        "redis_status": redis_status,
        "total_kunjungan_redis": visits,
        "data_tersimpan_postgresql": [
            {"id": r[0], "nama": r[1], "pesan": r[2]} for r in rows
        ]
    })

@app.route('/tambah', methods=['POST'])
def tambah_data():
    data = request.get_json()
    nama = data.get('nama', 'Ayu Sartika')
    pesan = data.get('pesan', 'Tes persistensi data Docker')

    conn = get_db_connection()
    cur = conn.cursor()
    cur.execute('INSERT INTO catatan (nama, pesan) VALUES (%s, %s);', (nama, pesan))
    conn.commit()
    cur.close()
    conn.close()

    return jsonify({"status": "Berhasil disimpan ke PostgreSQL", "nama": nama, "pesan": pesan}), 201

if __name__ == '__main__':
    init_db()
    app.run(host='0.0.0.0', port=5000)
"@ | Set-Content -Encoding UTF8 "web\app.py"

@"
FROM python:3.11-slim

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py .

EXPOSE 5000

CMD ["python", "app.py"]
"@ | Set-Content -Encoding UTF8 "web\Dockerfile"

@"
server {
    listen 80;
    server_name localhost;

    location / {
        proxy_pass http://web:5000;
        proxy_set_header Host `$host;
        proxy_set_header X-Real-IP `$remote_addr;
        proxy_set_header X-Forwarded-For `$proxy_add_x_forwarded_for;
    }
}
"@ | Set-Content -Encoding UTF8 "nginx\default.conf"

@"
services:
  nginx:
    image: nginx:alpine
    container_name: ayu_nginx
    ports:
      - "8080:80"
    volumes:
      - ./nginx/default.conf:/etc/nginx/conf.d/default.conf:ro
    depends_on:
      - web
    networks:
      - frontend_net

  web:
    build: ./web
    container_name: ayu_web
    environment:
      - REDIS_HOST=redis
      - DB_HOST=db
      - DB_NAME=appdb
      - DB_USER=ayu
      - DB_PASS=rahasia123
    depends_on:
      db:
        condition: service_healthy
      redis:
        condition: service_started
    networks:
      - frontend_net
      - backend_net

  redis:
    image: redis:7-alpine
    container_name: ayu_redis
    networks:
      - backend_net

  db:
    image: postgres:15-alpine
    container_name: ayu_postgres
    environment:
      - POSTGRES_DB=appdb
      - POSTGRES_USER=ayu
      - POSTGRES_PASSWORD=rahasia123
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U ayu -d appdb"]
      interval: 5s
      timeout: 5s
      retries: 5
    networks:
      - backend_net

networks:
  frontend_net:
    driver: bridge
  backend_net:
    driver: bridge
    internal: true

volumes:
  pgdata:
"@ | Set-Content -Encoding UTF8 "docker-compose.yml"

Write-Host "SELESAI! Semua folder dan file berhasil dibuat." -ForegroundColor Green