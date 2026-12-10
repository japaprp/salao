import { PrismaClient, UserRole, WeekDay } from '@prisma/client';
import * as bcrypt from 'bcryptjs';

const safeFixtureUrl = /^mysql:\/\/lu_fixture:[a-z0-9]+@127\.0\.0\.1:3306\/salao_mobile_qa$/;
if (process.env.LU_QA_DISPOSABLE !== 'true' ||
    !safeFixtureUrl.test(process.env.DATABASE_URL ?? '')) {
  throw new Error('Use only the disposable mobile QA database.');
}

const prisma = new PrismaClient();

async function main() {
  if (await prisma.tenant.count() !== 0) {
    throw new Error('Use an empty migrated mobile QA database.');
  }

  const passwordHash = await bcrypt.hash('SalonMobileQa-Only-429!', 10);
  for (const company of ['alfa', 'beta']) {
    const tenant = await prisma.tenant.create({
      data: { name: `Salon QA ${company}`, subdomain: `qa-${company}` },
    });
    const tenantId = tenant.id;
    const customer = await prisma.user.create({
      data: {
        tenantId, email: 'mobile-qa@example.invalid', name: `Cliente ${company}`,
        passwordHash, role: UserRole.CLIENT,
      },
    });
    await prisma.client.create({ data: { tenantId, userId: customer.id } });
    const worker = await prisma.user.create({
      data: {
        tenantId, email: 'professional-qa@example.invalid', name: `Profissional ${company}`,
        passwordHash, role: UserRole.PROFESSIONAL,
      },
    });
    const professional = await prisma.professional.create({
      data: { tenantId, userId: worker.id },
    });
    const service = await prisma.service.create({
      data: { tenantId, name: `Servico exclusivo ${company}`, durationMinutes: 40, price: 25 },
    });
    await prisma.professionalService.create({
      data: { tenantId, professionalId: professional.id, serviceId: service.id },
    });
    await prisma.workingHour.createMany({
      data: Object.values(WeekDay).map(dayOfWeek => ({
        tenantId, professionalId: professional.id, dayOfWeek,
        startTime: '09:00', endTime: '17:00',
      })),
    });
  }
  console.log('Synthetic fixture: two companies and no real accounts.');
}

main().catch(() => {
  console.error('Mobile QA fixture could not be created.');
  process.exitCode = 1;
}).finally(() => prisma.$disconnect());
