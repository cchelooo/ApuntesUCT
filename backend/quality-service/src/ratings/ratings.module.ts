import { Module } from '@nestjs/common';
import { PrismaModule } from '../infrastructure/prisma/prisma.module';
import { RatingController } from './rating.controller';
import { RatingService } from './rating.service';
import { RatingDependencies } from './rating-dependencies';
import { RatingGuard } from './rating.guard';
@Module({
  imports: [PrismaModule],
  controllers: [RatingController],
  providers: [RatingService, RatingDependencies, RatingGuard],
})
export class RatingsModule {}
