# Bài 6: Load Balancing và Subdomain Routing toàn diện

* **Môn học:** [BE-105] DevOps
* **Session:** 11 - Reverse proxy với Nginx trong môi trường production
* **Học viên:** sonledev

File cấu hình hoàn chỉnh: [`nginx.conf`](nginx.conf).

## 1. Sơ đồ

```mermaid
flowchart LR
    C[Client] --> N[Nginx :80]
    N -->|admin.my-ecommerce.com| A[React Admin :4000]
    N -->|my-ecommerce.com/api/| U{upstream backend_api<br/>Round Robin}
    N -->|my-ecommerce.com/| F[Frontend :3000]
    U --> B1[Backend :8080]
    U --> B2[Backend :8081]
    U --> B3[Backend :8082]
```

## 2. Các phần chính

### Load Balancing với `upstream`

```nginx
upstream backend_api {
    zone backend_api 64k;
    server 127.0.0.1:8080 max_fails=1 fail_timeout=10s;
    server 127.0.0.1:8081 max_fails=1 fail_timeout=10s;
    server 127.0.0.1:8082 max_fails=1 fail_timeout=10s;
}
```

* Không ghi thuật toán nào thì Nginx dùng **Round Robin**: request 1 vào 8080, request 2 vào 8081, request 3 vào 8082, rồi quay lại.
* `zone` cho các worker dùng chung bộ đếm. Thiếu dòng này, mỗi worker tự đếm riêng nên tải có thể không đều.
* Dùng `127.0.0.1` thay cho `localhost` (cùng một máy): `localhost` có thể ứng với cả IPv4 và IPv6, khi đó Nginx tính mỗi dòng thành hai server.

### Subdomain với `server_name`

Nginx so header `Host` của request với `server_name` để chọn block:

| Tên miền | Đích |
| :--- | :--- |
| `admin.my-ecommerce.com` | React Admin, port 4000 |
| `my-ecommerce.com/api/...` | 3 Backend, chia tải |
| `my-ecommerce.com/...` | Frontend, port 3000 |
| Tên miền khác | Đóng kết nối (`444`) |

Đề chỉ yêu cầu phần `/api/` cho domain chính. Phần `/` đến Frontend port 3000 được thêm vào theo Bài 1 và Bài 2 để domain chính dùng được đầy đủ.

DNS cần có bản ghi cho cả `my-ecommerce.com` và `admin.my-ecommerce.com` trỏ về IP của VPS.

## 3. Khi server 8080 chết

1. Nginx gửi request đến 8080 và bị từ chối kết nối.
2. `proxy_next_upstream` chuyển ngay request đó sang server kế tiếp, khách không thấy lỗi.
3. Do `max_fails=1`, 8080 bị loại trong 10 giây (`fail_timeout`). Traffic chỉ còn đến 8081 và 8082.
4. Hết 10 giây, Nginx thử lại 8080 bằng một request thật. Nếu đã sống thì đưa vào vòng quay, nếu chưa thì loại tiếp.

Lưu ý:

* Đây là kiểm tra **thụ động**: Nginx chỉ biết server chết khi có request thật bị lỗi. Kiểm tra chủ động định kỳ (`health_check`) chỉ có ở bản thương mại NGINX Plus.
* Nếu Backend đã nhận một request `POST` rồi mới lỗi, Nginx mặc định **không** gửi lại sang server khác, để tránh tạo đơn hàng hai lần.
* Các Backend không nên lưu session trong bộ nhớ riêng, vì các request của một khách sẽ đến nhiều server khác nhau. Dùng JWT hoặc Redis.

## 4. Áp dụng trên VPS

```bash
sudo cp /etc/nginx/nginx.conf /etc/nginx/nginx.conf.bak
sudo cp nginx.conf /etc/nginx/nginx.conf      # Ubuntu: đổi "user nginx" thành "user www-data"
sudo nginx -t && sudo systemctl reload nginx
```

File này là cấu hình trọn vẹn và không nạp `sites-enabled`. Trên production nên bật thêm HTTPS (Bài 3) và giới hạn IP được vào trang admin.

## 5. Kiểm tra

`./test.sh` dựng Nginx cùng 5 ứng dụng giả lập bằng Docker, đếm số request mỗi Backend nhận, tắt 8080 rồi bật lại. Kết quả chạy thật nằm trong [`test-output.txt`](test-output.txt).

Các ứng dụng trong bài kiểm tra là bản giả lập, và tên miền được thử bằng header `Host`, chưa thử trên tên miền thật.
