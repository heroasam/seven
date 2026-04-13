workers 0
threads 1, 4
port ENV.fetch('PORT', 4567)
environment ENV.fetch('RACK_ENV', 'production')

# Timeout largo para scraping
worker_timeout 120
