import { CanActivate, ExecutionContext, Injectable } from '@nestjs/common';
import type { Request } from 'express';
import { RatingDependencies } from './rating-dependencies';
import type { RatingActor } from './rating-contract';
export type RatingRequest = Request & { actor: RatingActor };
@Injectable()
export class RatingGuard implements CanActivate {
  constructor(private readonly dependencies: RatingDependencies) {}
  async canActivate(context: ExecutionContext) {
    const req = context.switchToHttp().getRequest<RatingRequest>();
    req.actor = await this.dependencies.identity(req.headers.authorization);
    return true;
  }
}
