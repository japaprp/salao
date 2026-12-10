const { deepStrictEqual, strictEqual } = require('node:assert/strict');
const { PrismaClient } = require('@prisma/client');
const fixtureUrl = 'mysql://lu_fixture:luqatest@127.0.0.1:3306/salao_mobile_qa';
if (process.env.GITHUB_ACTIONS !== 'true' ||
    process.env.LU_QA_DISPOSABLE !== 'true' ||
    process.env.DATABASE_URL !== fixtureUrl) {
  throw new Error('The probe requires the isolated loopback CI database.');
}

const prisma = new PrismaClient();
async function main() {
  const migrations = await prisma.$queryRaw`
    SELECT migration_name FROM _prisma_migrations
    WHERE finished_at IS NOT NULL AND rolled_back_at IS NULL
    ORDER BY migration_name
  `;
  deepStrictEqual(migrations.map(row => row.migration_name), [
    '202604190001_initial_schema',
    '202605280001_expand_refresh_token_length',
  ]);
  const bookings = await prisma.appointment.findMany({
    include: { tenant: true, client: true, service: true, professional: true },
  });
  strictEqual(bookings.length, 2);
  deepStrictEqual(bookings.map(row => row.tenant.subdomain).sort(), ['qa-alfa', 'qa-beta']);
  for (const row of bookings) {
    strictEqual(row.client.tenantId, row.tenantId);
    strictEqual(row.service.tenantId, row.tenantId);
    strictEqual(row.professional.tenantId, row.tenantId);
    strictEqual(row.service.name, `Servico exclusivo ${row.tenant.subdomain.slice(3)}`);
  }
  console.log('PASS: two migrations, repeat deploy, one persisted booking per company, and all relations scoped.');
}
main().catch(() => {
  console.error('TiDB rehearsal did not meet the booking or migration assertions.');
  process.exitCode = 1;
}).finally(() => prisma.$disconnect());
