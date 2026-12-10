# Ensaio Salão da Lu em TiDB descartável

Base `e2f3001`. A branch de QA usa imagem oficial TiDB 8.5.4 em modo local com UniStore, porta pública desativada (apenas loopback), MySQL client isolado e banco/usuário exclusivamente fictícios. Não usa a conta TiDB Cloud Starter, serviço existente, nem credenciais da aplicação real. Não altera provider, migrations, regras de reserva ou configuração do backend oficial.

Executa as migrations Prisma originais, load fictício em duas empresas e o smoke existente em HTTPS: login, serviços/profissional, horários, duas tentativas simultâneas no mesmo horário com HTTP 201/409 e exatamente uma reserva persistida por empresa. Reaplica as migrations sem alteração e compara as relações entre cada reserva e sua empresa. Se a sintaxe de migração, transações, restrições ou comportamento de reserva divergirem, mantém o resultado reprovado em vez de pular a etapa.

Esse ensaio não comprova TiDB Cloud Starter, TLS entre backend e banco remoto, limites/custos, concorrência distribuída, backup ou equivalência completa com MySQL. Só considerar a opção remota depois de validar o perfil específico e o destino separado.
