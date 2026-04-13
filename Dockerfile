FROM ruby:3.2-bookworm

# Instalar dependencias del sistema + Python 3.11
RUN apt-get update && apt-get install -y \
    build-essential \
    default-libmysqlclient-dev \
    python3.11 \
    python3.11-venv \
    python3-pip \
    curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Copiar Gemfile primero para cachear dependencias
COPY Gemfile Gemfile.lock ./
RUN bundle install

# Crear venv de Python e instalar dependencias
COPY requirements.txt ./
RUN python3.11 -m venv venv && \
    venv/bin/pip install --upgrade pip && \
    venv/bin/pip install -r requirements.txt && \
    venv/bin/playwright install chromium && \
    venv/bin/playwright install-deps chromium

# Copiar el resto de la aplicación
COPY . .

# Crear directorio temporal
RUN mkdir -p tmp

EXPOSE 4545

CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
