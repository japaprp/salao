# Reserva de QA pelo cliente Flutter

Este ensaio parte do PR #4 (`b5b6fba`), sem usar API, saldo, cadastro ou chaves da loja reais. O workflow `Mobile booking against isolated HTTPS API` inicia o NestJS por trás de TLS em loopback com CA descartável e um MySQL descartável, aplica as migrações Prisma, e cria duas empresas sintéticas. Usa o mesmo e-mail reservado `example.invalid` em duas contas independentes.

O teste usa as classes de rede, autenticação, cache de sessão e agenda do app. Verifica identidade do perfil, catálogo e horários, duas reservas persistidas separadamente, alternância de conta no mesmo cliente, logout e rejeição do TLS sem a CA. A CA só existe no teste; não há bypass de certificado, mudança de confiança do release ou servidor publicamente exposto. O teste automatizado age nas classes do app, não em todos os controles visuais.

Há dois jobs independentes: Flutter VM com armazenamento em memória e Android x86_64 com plugin de armazenamento real, pacote temporário `.qa` em modo debug e rede via `adb reverse` estritamente para o emulador. Cada job recebe seu próprio banco. A CA e o APK de teste de integração não são distribuídos. O ensaio não substitui QA ARM64, API HTTPS persistente, certificado oficial, revisão de publicação, nem testes no S21.
