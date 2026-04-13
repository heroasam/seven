require 'sinatra'
require 'sinatra/json'
require 'dotenv/load'
require 'mysql2'
require 'securerandom'
require 'open3'
require 'fileutils'
require 'time'
require 'logger'

# Configuración de timeouts
set :bind, '0.0.0.0'
set :port, ENV['PORT'] || 4567
set :logging, true

# Logger personalizado
LOG = Logger.new(STDOUT)
LOG.level = Logger::INFO


# Conexión a BD
def db_client
  @db_client ||= Mysql2::Client.new(
    host: ENV['DB_HOST'],
    username: ENV['DB_USER'],
    password: ENV['DB_PASSWORD'],
    database: ENV['DB_NAME'],
    port: ENV['DB_PORT']&.to_i || 3306,
    reconnect: true
  )
end

# Helper para generar nombre aleatorio
def generate_random_filename
  SecureRandom.alphanumeric(20)
end

# Endpoint principal
post '/api/generate-report' do
  content_type :json
  LOG.info "[1/7] Iniciando generate-report"
  
  # Validar entrada
  begin
    data = JSON.parse(request.body.read)
    dni = data['dni']&.to_s.strip
    sexo = data['sexo']&.to_s.strip.upcase
    LOG.info "[2/7] Datos recibidos: dni=#{dni}, sexo=#{sexo}"
    
    unless dni && sexo
      LOG.warn "[ERROR] Parámetros faltantes"
      status 400
      return json error: 'Parámetros requeridos: dni, sexo'
    end
  rescue JSON::ParserError
    LOG.error "[ERROR] JSON inválido"
    status 400
    return json error: 'JSON inválido'
  end

  # Generar nombre de archivo único
  filename = "#{generate_random_filename}.pdf"
  output_path = File.join('tmp', filename)
  FileUtils.mkdir_p('tmp')
  LOG.info "[3/7] Archivo temporal: #{output_path}"

  begin
    # Ejecutar scraper
    LOG.info "[4/7] Ejecutando scraper..."
    env = { 'DNI' => dni, 'SEXO' => sexo, 'OUTPUT_PATH' => output_path }
    stdout, stderr, status = Open3.capture3(env, 'venv/bin/python', 'scraper.py')

    unless status.success?
      LOG.error "[ERROR] Scraper falló: #{stderr}"
      status 500
      return json error: 'Error en scraping', details: stderr
    end

    result = JSON.parse(stdout)
    if !result['success']
      LOG.error "[ERROR] Scraper error: #{result['error']}"
      status 500
      return json error: 'Error en scraping', details: result['error']
    end
    LOG.info "[4/7] Scraper OK - nombre: #{result['nombre']}"

    # Obtener idcliente
    LOG.info "[5/7] Consultando BD por dni=#{dni}"
    idcliente = db_client.query("select id from clientes where dni=#{dni}").first&.[]('id')
    LOG.info "[5/7] idcliente=#{idcliente}"

    # Subir archivo a GCloud via API externa
    LOG.info "[6/7] Subiendo archivo a GCloud..."
    upload_response = `curl -sS -X POST "http://localhost:4544/subirgcloud" -F "bucket=rx02" -F "file=@#{output_path}" 2>&1`
    LOG.info "[6/7] Curl response raw: '#{upload_response}'"
    upload_result = JSON.parse(upload_response)
    LOG.info "[6/7] Upload result: #{upload_result}"
    public_url = upload_result['url_publica']
    LOG.info "[6/7] Upload OK - url: #{public_url}"

    # Actualizar base de datos
    LOG.info "[7/7] Actualizando BD..."
    query = "UPDATE clientes SET url_informe = ?, nombre_capturado=?  WHERE id = ?"
    db_client.prepare(query).execute(public_url, result['nombre'], idcliente)
    LOG.info "[7/7] Completado exitosamente"
    
    # Respuesta exitosa
    status 200
    json(
      success: true,
      idcliente: idcliente,
      nombre: result['nombre'],
      url_informe: public_url,
      filename: filename
    )

  rescue Mysql2::Error => e
    LOG.error "[ERROR] DB: #{e.message}"
    status 500
    json error: 'Error de base de datos', details: e.message
  rescue => e
    LOG.error "[ERROR] Interno: #{e.message}"
    status 500
    json error: 'Error interno', details: e.message
  ensure
    # Limpiar archivo temporal
    File.delete(output_path) if File.exist?(output_path)
  end
end

# Health check
get '/api/health' do
  json status: 'healthy', timestamp: Time.now.iso8601
end
