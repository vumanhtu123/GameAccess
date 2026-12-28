import {DatabaseSync} from 'node:sqlite';
import {readdirSync,readFileSync} from 'node:fs';
export class D1 {
 constructor(path=':memory:'){this.raw=new DatabaseSync(path);this.raw.exec('PRAGMA foreign_keys=ON');for(const f of readdirSync(new URL('../drizzle/',import.meta.url)).filter(f=>f.endsWith('.sql')).sort())this.raw.exec(readFileSync(new URL('../drizzle/'+f,import.meta.url),'utf8'));}
 prepare(sql){const db=this;return {sql,params:[],bind(...params){return {...this,params};},async first(){return db.raw.prepare(this.sql).get(...this.params)||null;},async all(){return {success:true,results:db.raw.prepare(this.sql).all(...this.params)};},async run(){const r=db.raw.prepare(this.sql).run(...this.params);return {success:true,results:[],meta:{changes:r.changes}};}};}
 async batch(commands){this.raw.exec('BEGIN');try{const result=[];for(const c of commands)result.push(/^\s*(SELECT|WITH|PRAGMA)/i.test(c.sql)?await c.all():await c.run());this.raw.exec('COMMIT');return result;}catch(e){this.raw.exec('ROLLBACK');throw e;}}
}
