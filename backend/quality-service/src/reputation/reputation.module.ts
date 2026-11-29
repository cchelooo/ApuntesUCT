import { Module } from '@nestjs/common';
import { PrismaModule } from '../infrastructure/prisma/prisma.module';
import { ReputationController } from './reputation.controller';
import { ReputationService } from './reputation.service';
import { ReputationMaterialClient } from './reputation-material.client';
@Module({
  imports: [PrismaModule],
  controllers: [ReputationController],
  providers: [ReputationService, ReputationMaterialClient],
})
export class ReputationModule {}
