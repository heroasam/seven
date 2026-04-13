require './app'

# Configurar Puma para manejar requests largos
configure do
  set :server, :puma
  set :server_settings, 
      :timeout => 120,  # 2 minutos de timeout
      :threads => '1:4'
end

run Sinatra::Application
