# Android release checklist

Estado atual do projeto mobile:

- `applicationId` ainda esta generico: `com.salaodalu.salao_da_lu_mobile`
- release exige uma chave autorizada; não há fallback para a chave de debug
- nome exibido do app ainda esta tecnico: `salao_da_lu_mobile`
- icones e branding ainda estao no padrao gerado pelo Flutter
- a API HTTPS de produção precisa ser aprovada e informada em cada build de release

## Proximo passo imediato

Fechar a identidade de release Android:

1. definir o `applicationId` final
2. definir nome publico do app
3. trocar icones e splash
4. configurar assinatura de release

Sem isso, nao faz sentido gerar pacote para Play Store.

## O que precisa ficar pronto antes do upload

### 1. Identidade do app

- ajustar `applicationId` em `android/app/build.gradle.kts`
- ajustar `android:label` em `android/app/src/main/AndroidManifest.xml`
- substituir `ic_launcher` por icones finais
- alinhar package Kotlin se o `applicationId` mudar

### 2. Assinatura e build release

- Manter o identificador atual. Se já houver APK distribuído, conferir o certificado usado antes de gerar uma nova chave.
- Copiar `android/key.properties.example` para `android/key.properties` e configurar a chave autorizada fora do repositório. Nunca enviar a chave ou senhas por chat.
- Com Flutter `3.44.1` e JDK 17, rodar `flutter pub get`, `flutter analyze` e `flutter test`. O modo debug local continua independente da chave.
- Gerar APK para distribuição direta somente com a API aprovada: `flutter build apk --release --dart-define=API_BASE_URL=https://agenda.example.test/api` (substituir a URL fictícia).
- Para Google Play, usar `flutter build appbundle --release` com a mesma opção de API. AAB não é instalável diretamente.
- Conferir o APK com `apksigner verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk` e comparar o SHA-256 com o certificado autorizado, antes de testar a atualização em aparelho separado. Gerar o arquivo não publica o APK.

### 3. Ambiente de producao

- Definir uma única `API_BASE_URL` HTTPS da API aprovada, terminada em `/api`. Release rejeita configuração ausente, HTTP, localhost e URLs com credenciais, query ou fragmento.
- Em desenvolvimento, sem configuração explícita, permanecem os endpoints locais existentes.
- validar CORS e headers do backend para o dominio final

### 4. Politicas e compliance

- politica de privacidade publica
- formulario de Data safety na Play Console
- revisar permissoes Android efetivamente usadas
- revisar coleta de dados, autenticacao e armazenamento local

### 5. Qualidade minima

- fluxo real de cadastro/login
- fluxo real de agendamento
- tratamento de erro e loading
- testes em Android fisico
- revisao de performance e crash

### 6. Materiais da Play Store

- descricao curta e longa
- screenshots reais
- icone 512x512
- feature graphic
- classificacao de conteudo
- faixa etaria e categoria

## Ordem recomendada

1. branding Android e assinatura
2. integrar auth real com backend
3. implementar agendamento real
4. configurar ambiente de producao
5. gerar AAB
6. subir em teste interno fechado
7. corrigir feedback
8. preparar listagem final da Play Store
