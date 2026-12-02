import { Module } from '@nestjs/common';
import { PrismaModule } from '../infrastructure/prisma/prisma.module';
import { PublishedSignalsClient } from './published-signals.client';
import { SearchSignalsService } from './search-signals.service';
import { SearchSignalsController } from './search-signals.controller';
@Module({
  imports: [PrismaModule],
  controllers: [SearchSignalsController],
  providers: [PublishedSignalsClient, SearchSignalsService],
})
export class SearchSignalsModule {}
