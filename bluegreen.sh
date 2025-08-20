#!/bin/bash
set -euo pipefail

# Variables
APP_NAME="myapp"
BLUE_PORT=5001
GREEN_PORT=5002
NGINX_CONF="/etc/nginx/conf.d/app.conf"
HEALTH_ENDPOINT="/health"
GIT_REPO="https://github.com/your-username/your-app.git"

# Functions
deploy() {
    local color=$1
    local port=$2

    echo "Deploying $color version on port $port..."
    docker build -t ${APP_NAME}:${color} .
    docker run -d --name ${APP_NAME}-${color} -p ${port}:80 ${APP_NAME}:${color}
}

health_check() {
    local port=$1
    echo "Running health check on port $port..."
    for i in {1..10}; do
        if curl -s http://localhost:${port}${HEALTH_ENDPOINT} | grep "OK"; then
            echo "Health check passed ✅"
            return 0
        fi
        echo "Retrying health check..."
        sleep 3
    done
    echo "Health check failed ❌"
    return 1
}

switch_traffic() {
    local port=$1
    echo "Switching Nginx to route traffic to port $port..."
    cat > $NGINX_CONF <<EOF
server {
    listen 80;
    location / {
        proxy_pass http://127.0.0.1:${port};
    }
}
EOF
    nginx -s reload
}

rollback() {
    echo "Rolling back to Blue..."
    switch_traffic $BLUE_PORT
}

# Main logic
echo "Pulling latest code..."
git pull origin main

ACTIVE_COLOR=$(docker ps --format '{{.Names}}' | grep ${APP_NAME}-blue || true)

if [[ -n "$ACTIVE_COLOR" ]]; then
    echo "Blue is active → deploying Green..."
    deploy green $GREEN_PORT
    if health_check $GREEN_PORT; then
        switch_traffic $GREEN_PORT
        docker rm -f ${APP_NAME}-blue || true
    else
        rollback
        docker rm -f ${APP_NAME}-green || true
    fi
else
    echo "No active Blue found → deploying Blue..."
    deploy blue $BLUE_PORT
    if health_check $BLUE_PORT; then
        switch_traffic $BLUE_PORT
    else
        echo "Initial deployment failed ❌"
        exit 1
    fi
fi
