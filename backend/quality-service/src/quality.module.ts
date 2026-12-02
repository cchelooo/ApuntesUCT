import { SearchSignalsModule } from './search-signals/search-signals.module';
import { ReputationModule } from './reputation/reputation.module';
import { RatingsModule } from './ratings/ratings.module';
import { ModerationModule } from './moderation.module';
import { FavoritesModule } from './favorites/favorites.module';
import { ReportsModule } from './reports/reports.module';
import { Module } from '@nestjs/common';
import { CheckQualityHealth } from './application/check-quality-health';
import { PersistenceHealthPort } from './application/ports/persistence-health.port';
import { PrismaModule } from './infrastructure/prisma/prisma.module';
import { PrismaHealthAdapter } from './infrastructure/prisma/prisma-health.adapter';
import { HealthController } from './presentation/controllers/health.controller';

@Module({
  imports: [
    SearchSignalsModule,
    ReputationModule,
    PrismaModule,
    ModerationModule,
    ReportsModule,
    RatingsModule,
    FavoritesModule,
  ],
  controllers: [HealthController],
  providers: [
    CheckQualityHealth,
    { provide: PersistenceHealthPort, useClass: PrismaHealthAdapter },
  ],
})
export class QualityModule {}
