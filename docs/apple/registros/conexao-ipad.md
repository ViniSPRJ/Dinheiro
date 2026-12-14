# Conexão do iPad · proposta de homologação

O iPad e o Mac devem usar a mesma API privada HTTPS, cada dispositivo com o próprio login. A API e o banco precisam permanecer em um host disponível independentemente do Mac de uso diário. O endereço de homologação ainda precisa ser definido. Nenhum host foi provisionado.

1. Escolher um servidor privado com disponibilidade contínua. Restringir o acesso via Tailscale aos usuários e dispositivos autorizados e ao serviço HTTPS. Manter banco, portas internas e endpoints de modelos inacessíveis ao cliente. Não publicar portas na internet.
2. Usar nome DNS estável e certificado confiável pelo sistema. Configurar a URL terminada em `/api` no [formulário](../../../apps/ios/Dinheiro/Views/LoginForm.swift). Em aparelho físico, localhost aponta para o próprio aparelho. Não importar a raiz temporária usada no teste de bancada. A configuração do cookie de homologação precisa emitir Secure e HttpOnly.
3. Validar com uma conta de teste simultaneamente no Mac e no iPad. Conferir BRL e USD, expirar o acesso de um dispositivo, renovar, sair e conferir que o outro continua autenticado. Nenhum token via QR ou exportação de sessão.
4. Repetir em Wi-Fi e rede celular autorizada, com o Mac desligado. Interromper a rede privada, validar recuperação e comparar os saldos após reconectar. Testar orientação, Split View e teclado externo. Medir dez entradas e atualizações. Registrar separadamente latência do servidor e da tela.
5. Tratar GLM e Qwen como recursos opcionais atrás do backend. Desligar os Macs de inferência não pode interromper a consulta financeira ou disparar uma chamada para a nuvem. O fluxo de documentos segue a [especificação de importação](importacao.md).

Aprovar somente após verificar a versão da API, as migrações, o certificado, os acessos permitidos e negados e a ausência de exposição pública. Simuladores validam o aplicativo, mas não comprovam a conectividade do iPad físico.
