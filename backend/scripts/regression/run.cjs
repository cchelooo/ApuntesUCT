// Reutiliza las suites existentes; no modifica la lógica de los servicios.
const { spawn, execFileSync } = require('node:child_process');
const { mkdirSync, readFileSync, writeFileSync, readdirSync } = require('node:fs');
const { resolve, join } = require('node:path');
const { randomUUID, createHash } = require('node:crypto');
const { once } = require('node:events');
const { createServer } = require('node:net');
const { summarizeTap, redact, passed } = require('./support.cjs');
const backend = resolve(__dirname, '../..');
const runId = 'regression_' + randomUUID().replaceAll('-', '');
const output = resolve(process.env.REGRESSION_OUTPUT_DIR || join(backend, 'regression-results', runId));
mkdirSync(output, { recursive: true });
const summary = { runId, startedAt: new Date().toISOString(), node: process.version, platform: process.platform, status: 'RUNNING', steps: [] };
const env = { ...process.env, NODE_ENV: 'test', FORCE_COLOR: '0', NO_COLOR: '1' };
// No contaminar suites que crean sus propios tokens con credenciales de desarrollo.
for (const key of Object.keys(env)) if (key.startsWith('JWT_')) delete env[key];
const connections = {};
const clients = [];
let catalog, catalogLog = '', storageReady = false, completed = false;
const clean = (value) => redact(value, [backend, ...Object.values(connections), env.REGRESSION_MINIO_SECRET_KEY || '']);
const save = () => writeFileSync(join(output, 'summary.json'), JSON.stringify(summary, null, 2) + '\n');
function fingerprint() {
  const hash = createHash('sha256');
  function walk(dir) {
    for (const item of readdirSync(dir,{withFileTypes:true}).sort((a,b)=>a.name.localeCompare(b.name))) {
      if (['node_modules','dist','coverage','regression-results','.git'].includes(item.name) || item.name.startsWith('.env') || /\.(pem|key)$/.test(item.name)) continue;
      const path=join(dir,item.name);
      if(item.isDirectory()) walk(path);
      else if(item.isFile()){ hash.update(path.slice(backend.length)); hash.update(readFileSync(path)); }
    }
  }
  walk(backend); return hash.digest('hex');
}
async function step(name, args, options = {}) {
  const row={ name, startedAt:new Date().toISOString(), command:[process.execPath,...args].map(clean), log:name+'.log', status:'RUNNING' };
  summary.steps.push(row);save();console.log('RUN '+name);
  const start=Date.now();let text='',timedOut=false;
  const child=spawn(process.execPath,args,{cwd:options.cwd||backend,env:{...env,...options.env},stdio:['ignore','pipe','pipe']});
  child.stdout.on('data',data=>{text+=data;});child.stderr.on('data',data=>{text+=data;});
  const timer=setTimeout(()=>{timedOut=true;child.kill('SIGKILL');},options.timeout||300000);
  try {
    row.exitCode=await new Promise((res,rej)=>{child.once('error',rej);child.once('close',res);});
    row.durationMs=Date.now()-start;
    if(options.tap) row.tests=summarizeTap(text);
    if(options.jest){
      const data=JSON.parse(readFileSync(options.jest,'utf8'));
      row.tests={total:data.numTotalTests,passed:data.numPassedTests,failed:data.numFailedTests,skipped:data.numPendingTests+data.numTodoTests};
      writeFileSync(options.jest,clean(JSON.stringify(data,null,2))+'\n');
    }
    row.status=passed(row.exitCode,row.tests,timedOut)?'PASS':'FAIL';
    if(timedOut)row.reason='Tiempo máximo excedido';
    if(row.tests?.skipped)row.reason='Pruebas omitidas: no se acepta como regresión completa';
  } catch(error){ row.status='FAIL';row.reason=clean(error.message); }
  finally {clearTimeout(timer);writeFileSync(join(output,row.log),clean(text));save();}
  console.log(row.status+' '+name+(row.tests?' '+JSON.stringify(row.tests):''));
  return row.status==='PASS';
}
async function npm(name,args){
  if(!process.env.npm_execpath)throw new Error('Ejecutar mediante npm run test:regression desde backend');
  return step(name,[process.env.npm_execpath,...args]);
}
async function jest(name,service,config){
  const report=join(output,name+'.json');
  return step(name,[require.resolve('jest/bin/jest'),'--ci','--runInBand','--json','--outputFile='+report,...(config?['--config',config]:[])],{cwd:join(backend,service),jest:report,env:service==='material-service'?{NODE_OPTIONS:'--experimental-vm-modules'}:{}});
}
const nodeTests=(name,files,cwd=backend,extraEnv={})=>step(name,['--test','--test-reporter=tap',...files],{cwd,tap:true,env:extraEnv});
async function waitHttp(url){
  let last;
  for(let n=0;n<30;n++){
    try {const response=await fetch(url,{signal:AbortSignal.timeout(1000)});await response.body?.cancel();if(response.ok)return;last=new Error('HTTP '+response.status);}
    catch(error){last=error;}
    await new Promise(res=>setTimeout(res,250));
  }
  throw last||new Error('Servicio no disponible');
}
async function main(){
  summary.sourceSha256=fingerprint();
  try{summary.gitCommit=execFileSync('git',['rev-parse','HEAD'],{cwd:backend,encoding:'utf8'}).trim();summary.gitStatus=execFileSync('git',['status','--porcelain'],{cwd:backend,encoding:'utf8'}).trim();}catch{summary.gitCommit=null;}
  for(const name of ['AUTH','QUALITY','MATERIAL','CATALOG']){
    const raw=env['REGRESSION_TEST_'+name+'_DATABASE_URL'];if(!raw)throw new Error('Falta REGRESSION_TEST_'+name+'_DATABASE_URL');
    const url=new URL(raw);
    if(!['postgres:','postgresql:'].includes(url.protocol)||!['localhost','127.0.0.1','[::1]'].includes(url.hostname)||url.pathname!=='/'+name.toLowerCase()+'_db')throw new Error('Usar PostgreSQL LOCAL de pruebas: '+name.toLowerCase()+'_db');
    connections[name]=url.toString();
  }
  for(const name of ['ENDPOINT','PORT','ACCESS_KEY','SECRET_KEY']){
    if(!env['REGRESSION_MINIO_'+name])throw new Error('Falta REGRESSION_MINIO_'+name);
    env['MINIO_'+name]=env['REGRESSION_MINIO_'+name];
  }
  if(!['127.0.0.1','localhost'].includes(env.MINIO_ENDPOINT))throw new Error('MinIO debe ser local y exclusivo de pruebas');
  env.MINIO_USE_SSL='false';env.MINIO_BUCKET='regression-'+randomUUID();
  env.MATERIAL_TEST_MINIO='1';env.MATERIAL_TEST_UPLOAD='1';env.MATERIAL_TEST_GATEWAY='1';
  env.MATERIAL_TEST_DATABASE_URL=connections.MATERIAL;env.QUALITY_TEST_DATABASE_URL=connections.QUALITY;
  for(const prefix of ['MODERATION','REPORTS','FAVORITES','RATINGS','REPUTATION','SEARCH_QUALITY'])for(const service of ['AUTH','QUALITY','MATERIAL'])env[prefix+'_TEST_'+service+'_DATABASE_URL']=connections[service];
  if(!await npm('build',['run','build']))throw new Error('Build bloqueante: no ejecutar dist antiguo');
  try {
    await waitHttp('http://'+env.MINIO_ENDPOINT+':'+env.MINIO_PORT+'/minio/health/ready');
    storageReady=true;
  }catch(error){summary.steps.push({name:'minio-preflight',status:'BLOCKED',reason:clean(error.message)});save();console.log('BLOCKED MinIO; continúan suites independientes.');}
  for(const service of ['AUTH','CATALOG']){
    const url=new URL(connections[service]);url.searchParams.set('schema',runId);const scoped=url.toString();
    const {PrismaClient}=require('.prisma/'+service.toLowerCase()+'-client');const client=new PrismaClient({datasources:{db:{url:scoped}}});clients.push(client);
    const cwd=join(backend,service.toLowerCase()+'-service');
    if(!await step('migrate-'+service.toLowerCase(),[require.resolve('prisma/build/index.js',{paths:[cwd]}),'migrate','deploy'],{cwd,env:{DATABASE_URL:scoped}}))throw new Error('Preparación fallida: '+service);
    if(service==='AUTH')env.DATABASE_URL=scoped;else env.REGRESSION_CATALOG_SCOPED_URL=scoped;
  }
  const fixture=require('../../test/jwt-fixture.cjs').jwtFixture();
  const socket=createServer();socket.listen(0,'127.0.0.1');await once(socket,'listening');const port=socket.address().port;await new Promise(res=>socket.close(res));
  env.CATALOG_SERVICE_URL='http://127.0.0.1:'+port+'/api/v1';env.MATERIAL_TEST_CATALOG_SERVICE_URL=env.CATALOG_SERVICE_URL;env.MATERIAL_TEST_CATALOG_AUTHORIZATION=fixture.authorization(undefined,'ADMIN');
  catalog=spawn(process.execPath,['catalog-service/dist/src/main.js'],{cwd:backend,env:{...env,...fixture.settings,DATABASE_URL:env.REGRESSION_CATALOG_SCOPED_URL,PORT:String(port)},stdio:['ignore','pipe','pipe']});
  catalog.on('error',error=>{catalogLog+=error.message;});catalog.stdout.on('data',data=>{catalogLog+=data;});catalog.stderr.on('data',data=>{catalogLog+=data;});
  await waitHttp('http://127.0.0.1:'+port+'/health');
  // La identidad de Catalog NO se propaga a Jest.
  for(const service of ['auth-service','quality-service','material-service','search-service','api-gateway']){
    await jest('unit-'+service,service);
    await jest('e2e-'+service,service,['quality-service','search-service'].includes(service)?'./test/jest-e2e.cjs':'./test/jest-e2e.json');
  }
  const files=service=>readdirSync(join(backend,service,'test')).filter(x=>x.endsWith('.integration.cjs')).sort().map(x=>'test/'+x);
  await nodeTests('integration-auth',files('auth-service'),join(backend,'auth-service'));
  if(storageReady)await nodeTests('integration-material',files('material-service'),join(backend,'material-service'),fixture.settings);
  else {
    await nodeTests('integration-material-database',['test/persistence.integration.cjs','test/materials.integration.cjs','test/create-material-version.integration.cjs'],join(backend,'material-service'));
    summary.steps.push({name:'integration-material-storage',status:'BLOCKED',reason:'Faltan create-material, material-admin, material-version-minio y storage.integration.cjs: MinIO no disponible'});save();
  }
  await nodeTests('integration-gateway',files('api-gateway'),join(backend,'api-gateway'));
  for(const name of ['moderation','reports','favorites','ratings','reputation'])await nodeTests('integration-'+name,['test/quality-'+name+'.integration.cjs']);
  await nodeTests('integration-search-quality',['test/search-quality.integration.cjs']);
  await nodeTests('integration-quality-persistence',['quality-service/test/persistence.integration.cjs']);
  await nodeTests('regression-runner',['scripts/regression/support.test.cjs']);
  await nodeTests('api-contracts',['scripts/api-docs.test.cjs']);
  await npm('lint',['run','lint',...['auth-service','quality-service','material-service','search-service','api-gateway'].map(x=>'--workspace='+x)]);
  completed=true;
}
main().catch(error=>{summary.error=clean(error.message);console.error(summary.error);}).finally(async()=>{
  const errors=[];
  if(catalog){
    if(catalog.exitCode===null&&catalog.pid){const closed=once(catalog,'close');catalog.kill('SIGTERM');await closed;}
    writeFileSync(join(output,'catalog.log'),clean(catalogLog));
  }
  for(const client of clients){
    try{await client.$executeRawUnsafe('DROP SCHEMA IF EXISTS "'+runId+'" CASCADE');}catch(error){errors.push(clean(error.message));}
    finally{try{await client.$disconnect();}catch(error){errors.push(clean(error.message));}}
  }
  summary.cleanupErrors=errors;summary.finishedAt=new Date().toISOString();
  summary.status=completed&&!summary.error&&!errors.length&&summary.steps.every(x=>x.status==='PASS')?'PASS':'FAIL';save();
  console.log('Resultado: '+summary.status+'. Evidencia: '+output);process.exitCode=summary.status==='PASS'?0:1;
});
