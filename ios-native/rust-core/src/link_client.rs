
// Original Aeri Link cryptography from aerilink.rs, its phone tests and airplay/pair.rs.
use super::link_pair as pair;
use pair::Cipher;
use base64::{Engine,engine::general_purpose::STANDARD as BASE64};
use num_bigint::BigUint;
use serde_json::{Value,json};
use sha2::{Sha512,Digest};
use std::ffi::{CStr,CString,c_char};
const USER:&[u8]=b"aeri-link";
const PREAMBLE:&[u8]=b"AERI\x01";
#[derive(Debug)] enum End {Failed(&'static str)}
struct Start{n:Vec<u8>,e:Vec<u8>}
fn h(parts: &[&[u8]]) -> Vec<u8> {
    Sha512::digest(parts.concat()).to_vec()
}

/// The server's side of SRP, which the phone has: it knows the code from being typed in.
struct Srp {
    salt: Vec<u8>,
    b: BigUint,
    v: BigUint,
    b_pub: Vec<u8>,
}

impl Srp {
    fn new(code: &str, salt: &[u8], secret: &[u8]) -> Self {
        let (n, g) = pair::group();
        let x = BigUint::from_bytes_be(&h(&[salt, &h(&[USER, b":", code.as_bytes()])]));
        let v = g.modpow(&x, n);
        let k = BigUint::from_bytes_be(&h(&[&n.to_bytes_be(), &pair::pad(g, 384)]));
        let b = BigUint::from_bytes_be(secret);
        let b_pub = ((k * &v + g.modpow(&b, n)) % n).to_bytes_be();
        Self { salt: salt.to_vec(), b, v, b_pub }
    }

    /// The proof it expects, the one it answers with, and the key, from the client's `A`.
    fn meet(&self, a_pub: &[u8]) -> (Vec<u8>, Vec<u8>, Vec<u8>) {
        let (n, g) = pair::group();
        let a = BigUint::from_bytes_be(a_pub);
        let u = BigUint::from_bytes_be(&h(&[&pair::pad(&a, 384), &pair::pad(&BigUint::from_bytes_be(&self.b_pub), 384)]));
        let key = h(&[&(a * self.v.modpow(&u, n)).modpow(&self.b, n).to_bytes_be()]);
        let xored: Vec<u8> = h(&[&n.to_bytes_be()]).iter().zip(h(&[&g.to_bytes_be()])).map(|(a, b)| a ^ b).collect();
        let m1 = h(&[&xored, &h(&[USER]), &self.salt, a_pub, &self.b_pub, &key]);
        let m2 = h(&[a_pub, &m1, &key]);
        (m1, m2, key)
    }
}


fn same(a: &[u8], b: &[u8]) -> bool {
    use sha2::{Digest, Sha512};
    // Of the hashes, which a guess can't be steered towards byte by byte.
    let (a, b) = (Sha512::digest(a), Sha512::digest(b));
    std::hint::black_box(a.iter().zip(&b).fold(0, |d, (x, y)| d | (x ^ y))) == 0
}
fn random() -> Result<Vec<u8>, End> {
    let mut out = vec![0; 32];
    getrandom::fill(&mut out).map_err(|_| End::Failed("no randomness"))?;
    Ok(out)
}
fn wipe(secret: &mut [u8]) {
    secret.fill(0);
    std::hint::black_box(secret);
}
fn pair_key(srp_key: &[u8], phone: &str, desktop: &str) -> [u8; 32] {
    pair::derive(srp_key, format!("{phone}{desktop}").as_bytes(), b"aeri-link pair")
}
fn half(r: &[u8]) -> Vec<u8> {
    let (n, g) = pair::group();
    pair::pad(&g.modpow(&BigUint::from_bytes_be(r), n), 384)
}
fn meet(r: &[u8], theirs: &[u8]) -> Option<Vec<u8>> {
    let (n, _) = pair::group();
    let one = BigUint::from(1u32);
    let e = BigUint::from_bytes_be(theirs) % n;
    if e == BigUint::ZERO || e == one || e == n - &one {
        return None;
    }
    Some(pair::pad(&e.modpow(&BigUint::from_bytes_be(r), n), 384))
}
fn session_keys(pair_key: &[u8], dh: &[u8], phone: &Start, desktop: &Start) -> ([u8; 32], [u8; 32]) {
    let mut ikm = [pair_key, dh].concat();
    let salt = [&phone.n[..], &desktop.n].concat();
    let key = |way: &[u8]| pair::derive(&ikm, &salt, &[way, &phone.e, &desktop.e].concat());
    let keys = (key(b"aeri-link p2d"), key(b"aeri-link d2p"));
    wipe(&mut ikm);
    keys
}
fn frame(v:&Value)->Vec<u8>{let t=v.to_string();let mut b=(t.len()as u32).to_be_bytes().to_vec();b.extend(t.as_bytes());b}
fn dec(v:&Value,k:&str,min:usize,max:usize)->Option<Vec<u8>>{let b=BASE64.decode(v.get(k)?.as_str()?).ok()?;(min..=max).contains(&b.len()).then_some(b)}
fn id(v:&str)->bool{v.len()==16&&v.bytes().all(|b|b.is_ascii_digit()||(b'a'..=b'f').contains(&b))}

const FEED_CAP:&str="feed-meta-v1";
fn exact(v:&Value,keys:&[&str])->bool{v.as_object().is_some_and(|o|o.len()==keys.len()&&keys.iter().all(|k|o.contains_key(*k)))}
fn label(v:&Value)->Option<&str>{v.as_str().filter(|s|s.len()<=256)}
fn checked_feed(v:&Value,n:u64)->Option<Value>{
 if v["t"]!="home_metadata"||v["n"].as_u64()!=Some(n){return None}
 let status=v["status"].as_str()?;
 if !["ok","unavailable","logged_out"].contains(&status){return None}
 if status!="ok"{return Some(json!({"t":"home_metadata","n":n,"status":status,"revision":"","shelves":[]}))}
 if !exact(v,&["t","n","status","revision","shelves"])||v.to_string().len()>512*1024{return None}
 let revision=v["revision"].as_str().filter(|x|!x.is_empty()&&x.len()<=128)?;
 let shelves=v["shelves"].as_array().filter(|s|s.len()<=30)?;
 let mut out=vec![];
 for shelf in shelves{
  if !exact(shelf,&["title","kind","rows","items"]){return None}
  let kind=shelf["kind"].as_str().filter(|s|["songs","cards"].contains(s))?;
  let rows=shelf["rows"].as_u64().filter(|x|(1..=5).contains(x))?;
  let mut items=vec![];
  for item in shelf["items"].as_array().filter(|x|x.len()<=30)?{
   if !exact(item,&["title","artist","album"]){return None}
   items.push(json!({"title":label(&item["title"])?,"artist":label(&item["artist"])?,"album":label(&item["album"])?}));
  }
  out.push(json!({"title":label(&shelf["title"])?,"kind":kind,"rows":rows,"items":items}));
 }
 Some(json!({"t":"home_metadata","n":n,"status":status,"revision":revision,"shelves":out}))
}
enum Phase {Pair(Srp),PairAck(String,[u8;32]),Open(Vec<u8>,Start,String,[u8;32]),Hello,Ready,Done}
pub struct Client{phone:String,name:String,phase:Phase,preamble:bool,raw:Vec<u8>,plain:Vec<u8>,cipher:Option<Cipher>,counter:u64,first:Vec<u8>,feed_cap:bool,feed_pending:Option<u64>}
impl Client{
 fn new(v:Value)->Option<Self>{
 let phone=v["phone"].as_str()?.to_owned();if !id(&phone){return None}
 let name="Daiki Music iPhone".to_owned();
 let (phase,first)=if let Some(code)=v["code"].as_str(){
 if code.len()!=6||!code.bytes().all(|b|b.is_ascii_digit()){return None}
 let mut secret=random().ok()?;let srp=Srp::new(code,&random().ok()?[..16],&secret);wipe(&mut secret);
 let msg=json!({"t":"pair","v":1,"id":phone,"name":name,"salt":BASE64.encode(&srp.salt),"B":BASE64.encode(&srp.b_pub)});
 (Phase::Pair(srp),msg)
 }else{
 let desktop=v["desktop"].as_str()?.to_owned();if !id(&desktop){return None}
 let key:[u8;32]=dec(&v,"key",32,32)?.try_into().ok()?;let r=random().ok()?;
 let start=Start{n:random().ok()?,e:half(&r)};
 let msg=json!({"t":"open","v":1,"id":phone,"n":BASE64.encode(&start.n),"e":BASE64.encode(&start.e)});
 (Phase::Open(r,start,desktop,key),msg)
 };
 let mut out=PREAMBLE.to_vec();out.extend(frame(&first));Some(Self{phone,name,phase,preamble:false,raw:vec![],plain:vec![],cipher:None,counter:0,first:out,feed_cap:false,feed_pending:None})
 }
 fn message(&mut self,v:Value,out:&mut Vec<u8>,events:&mut Vec<Value>)->Option<()>{
 let phase=std::mem::replace(&mut self.phase,Phase::Done);
 match phase{
 Phase::Pair(srp)=>{
 if v["t"]!="pair"||v["v"]!=1{return None}
 let desktop=v["id"].as_str()?.to_owned();if !id(&desktop){return None}
 let ap=dec(&v,"A",1,384)?;if (&BigUint::from_bytes_be(&ap)%pair::group().0.clone())==BigUint::ZERO{return None}
 let (m1,m2,mut k)=srp.meet(&ap);if !same(&m1,&dec(&v,"M1",64,64)?){wipe(&mut k);return None}
 let key=pair_key(&k,&self.phone,&desktop);wipe(&mut k);
 out.extend(frame(&json!({"t":"pair","M2":BASE64.encode(m2)})));self.phase=Phase::PairAck(desktop,key);
 },
 Phase::PairAck(desktop,key)=>{if v["t"]!="pair"||v["ok"]!=true{return None}events.push(json!({"t":"paired","desktop":desktop,"key":BASE64.encode(key)}));self.phase=Phase::Done;},
 Phase::Open(mut r,phone,desktop,mut key)=>{
 if v["t"]!="open"||v["v"]!=1||v["id"]!=desktop{return None}
 let other=Start{n:dec(&v,"n",32,32)?,e:dec(&v,"e",384,384)?};
 let mut dh=meet(&r,&other.e)?;let (p2d,d2p)=session_keys(&key,&dh,&phone,&other);wipe(&mut r);wipe(&mut key);wipe(&mut dh);
 self.cipher=Some(Cipher::with(p2d,d2p));self.phase=Phase::Hello;
 let hello=json!({"t":"hello","app":"phone","ver":"12","name":self.name,"now":0,"caps":["remote","speed",FEED_CAP]});
 out.extend(self.cipher.as_mut()?.seal(&frame(&hello)));
 },
 Phase::Hello=>{if v["t"]!="hello"||!v["caps"].as_array()?.iter().any(|x|x=="remote"){return None}self.phase=Phase::Ready;self.feed_cap=v["caps"].as_array()?.iter().any(|x|x==FEED_CAP);events.push(json!({"t":"connected","name":v["name"],"feedMeta":self.feed_cap}));out.extend(self.cipher.as_mut()?.seal(&frame(&json!({"t":"queue"}))));},
 Phase::Ready=>{self.phase=Phase::Ready;match v["t"].as_str()?{
 "state"|"tick"|"queue"|"ok"|"no"=>events.push(v),
 "home_metadata" if self.feed_cap=>{
  if let Some(n)=self.feed_pending{if v["n"].as_u64()==Some(n){self.feed_pending=None;if let Some(feed)=checked_feed(&v,n){events.push(feed)}else{events.push(json!({"t":"home_metadata_invalidated"}))}}}
 },
 "home_metadata_invalidated" if self.feed_cap=>{self.feed_pending=None;events.push(json!({"t":"home_metadata_invalidated"}));},
 "ping"=>out.extend(self.cipher.as_mut()?.seal(&frame(&json!({"t":"pong"})))),
 _=>{}
 }},
 Phase::Done=>return None
 }Some(())
 }
 fn feed(&mut self,b:&[u8])->Option<Value>{
 if self.raw.len()+b.len()>2*1024*1024{return None}self.raw.extend(b);
 let mut out=vec![];let mut events=vec![];
 if !self.preamble{if self.raw.len()<5{return Some(json!({"out":"","events":[]}))}if &self.raw[..5]!=PREAMBLE{return None}self.raw.drain(..5);self.preamble=true;}
 loop{
 if let Some(c)=self.cipher.as_mut(){c.open(&mut self.raw,&mut self.plain).ok()?;}
 let buf=if self.cipher.is_some(){&mut self.plain}else{&mut self.raw};
 if buf.len()<4{break}
 let len=u32::from_be_bytes(buf[..4].try_into().ok()?)as usize;
 let max=if self.cipher.is_some(){1<<20}else{4096};
 if len==0||len>max{return None}if buf.len()<4+len{break}
 let v=serde_json::from_slice(&buf[4..4+len]).ok()?;buf.drain(..4+len);self.message(v,&mut out,&mut events)?;
 if matches!(self.phase,Phase::Done){break}
 }
 Some(json!({"out":BASE64.encode(out),"events":events}))
 }
 fn command(&mut self,v:Value)->Option<Value>{
 if !matches!(self.phase,Phase::Ready){return None}
 let k=v["k"].as_str()?;
 let mut cmd=match k{
 "play"|"pause"|"next"|"prev"=>json!({"t":"cmd","k":k}),
 "seek"=>json!({"t":"cmd","k":k,"pos":v["pos"].as_u64()?.min(604800000)}),
 "jump"=>{let id=v["id"].as_str()?;if id.is_empty()||id.len()>128{return None}json!({"t":"cmd","k":k,"id":id,"index":v["index"].as_u64()?})},
 "queue"=>json!({"t":"queue"}),
 "home_metadata" if self.feed_cap=>json!({"t":"home_metadata"}),
 _=>return None};
 if k!="queue"{self.counter=self.counter.checked_add(1)?;cmd["n"]=self.counter.into();if k=="home_metadata"{self.feed_pending=Some(self.counter);}}
 Some(json!({"out":BASE64.encode(self.cipher.as_mut()?.seal(&frame(&cmd))),"events":[]}))
 }
}
fn result(v:Value)->*mut c_char{CString::new(v.to_string()).map(CString::into_raw).unwrap_or(std::ptr::null_mut())}
#[unsafe(no_mangle)]pub unsafe extern "C" fn aeri_link_new(s:*const c_char)->*mut Client{
 if s.is_null(){return std::ptr::null_mut()}let v=unsafe{CStr::from_ptr(s)};serde_json::from_slice(v.to_bytes()).ok().and_then(Client::new).map(|c|Box::into_raw(Box::new(c))).unwrap_or(std::ptr::null_mut())
}
#[unsafe(no_mangle)]pub unsafe extern "C" fn aeri_link_free(c:*mut Client){if !c.is_null(){drop(unsafe{Box::from_raw(c)})}}
#[unsafe(no_mangle)]pub unsafe extern "C" fn aeri_link_io(c:*mut Client,s:*const c_char)->*mut c_char{
 if c.is_null()||s.is_null(){return std::ptr::null_mut()}
 let c=unsafe{&mut*c};let s=unsafe{CStr::from_ptr(s)};let Ok(v)=serde_json::from_slice::<Value>(s.to_bytes())else{return std::ptr::null_mut()};
 let out=match v["op"].as_str(){
 Some("begin")=>Some(json!({"out":BASE64.encode(std::mem::take(&mut c.first)),"events":[]})),
 Some("feed")=>dec(&v,"bytes",0,1048576).and_then(|b|c.feed(&b)),
 Some("command")=>c.command(v),_=>None};
 out.map(result).unwrap_or(std::ptr::null_mut())
}
#[cfg(test)]mod tests{
use super::*;
#[test]fn original_srp_vector(){let salt:Vec<u8>=(0..16).collect();let p=Srp::new("123456",&salt,&[0x22;32]);let a=pair::srp_client(USER,b"123456",&salt,&p.b_pub,&[0x11;32]).unwrap();assert_eq!((a.m1,a.m2,a.key.clone()),p.meet(&a.a_pub));let hex=|b:&[u8]|b.iter().map(|b|format!("{b:02x}")).collect::<String>();assert_eq!(hex(&pair_key(&a.key,"0011223344556677","8899aabbccddeeff")),"65fb1893de20b7f1cbc3d4d89b2bcd0f734ff969eea0aeebba23d8f51037062f");}
#[test]fn secure_session_and_controls(){let phone=Start{n:vec![0x33;32],e:half(&[0x55;32])};let desktop=Start{n:vec![0x44;32],e:half(&[0x66;32])};let d=meet(&[0x55;32],&desktop.e).unwrap();let k=session_keys(&[7;32],&d,&phone,&desktop);let mut c=Client::new(json!({"phone":"0011223344556677","code":"123456"})).unwrap();c.phase=Phase::Ready;c.cipher=Some(Cipher::with(k.0,k.1));c.preamble=true;let mut tv=Cipher::with(k.1,k.0);let mut raw=dec(&c.command(json!({"k":"seek","pos":4500})).unwrap(),"out",1,1024).unwrap();let mut plain=vec![];tv.open(&mut raw,&mut plain).unwrap();let msg:Value=serde_json::from_slice(&plain[4..]).unwrap();assert_eq!(msg["pos"],4500);assert!(c.command(json!({"k":"add","track":{}})).is_none());let state=tv.seal(&frame(&json!({"t":"state","playing":true,"track":{"id":"fixture"}})));assert_eq!(c.feed(&state).unwrap()["events"][0]["playing"],true);assert!(c.feed(&state).is_none());}
}

#[cfg(test)]mod protocol_tests{
 use super::*;
 fn output(v:Value)->Vec<u8>{dec(&v,"out",0,2*1024*1024).unwrap()}
 fn plain(b:&[u8])->Value{serde_json::from_slice(&b[4..]).unwrap()}
 #[test]fn pairing_reconnect_and_queue_roundtrip(){
  let phone="0011223344556677";let tv="8899aabbccddeeff";
  let mut c=Client::new(json!({"phone":phone,"code":"123456"})).unwrap();
  let first=plain(&c.first[5..]);let salt=dec(&first,"salt",16,16).unwrap();let b=dec(&first,"B",1,384).unwrap();
  let proofs=pair::srp_client(USER,b"123456",&salt,&b,&[0x11;32]).unwrap();
  let mut reply=PREAMBLE.to_vec();reply.extend(frame(&json!({"t":"pair","v":1,"id":tv,"A":BASE64.encode(&proofs.a_pub),"M1":BASE64.encode(&proofs.m1)})));
  assert_eq!(output(c.feed(&reply[..2]).unwrap()).len(),0);
  let m2=plain(&output(c.feed(&reply[2..]).unwrap()));assert!(same(&dec(&m2,"M2",64,64).unwrap(),&proofs.m2));
  let paired=c.feed(&frame(&json!({"t":"pair","ok":true}))).unwrap();let key=paired["events"][0]["key"].as_str().unwrap();
  assert_eq!(BASE64.decode(key).unwrap(),pair_key(&proofs.key,phone,tv));
  let mut c=Client::new(json!({"phone":phone,"desktop":tv,"key":key})).unwrap();let first=plain(&c.first[5..]);
  let phone_start=Start{n:dec(&first,"n",32,32).unwrap(),e:dec(&first,"e",384,384).unwrap()};
  let tv_start=Start{n:vec![0x44;32],e:half(&[0x66;32])};let dh=meet(&[0x66;32],&phone_start.e).unwrap();let keys=session_keys(&BASE64.decode(key).unwrap(),&dh,&phone_start,&tv_start);
  let mut reply=PREAMBLE.to_vec();reply.extend(frame(&json!({"t":"open","v":1,"id":tv,"n":BASE64.encode(&tv_start.n),"e":BASE64.encode(&tv_start.e)})));
  let mut tv_cipher=Cipher::with(keys.1,keys.0);reply.extend(tv_cipher.seal(&frame(&json!({"t":"hello","name":"Test TV","caps":["remote","speed"]}))));
  let res=c.feed(&reply).unwrap();assert_eq!(res["events"][0]["t"],"connected");
  let mut raw=output(res);let mut plainbytes=vec![];tv_cipher.open(&mut raw,&mut plainbytes).unwrap();
  let l=u32::from_be_bytes(plainbytes[..4].try_into().unwrap())as usize;let hello:Value=serde_json::from_slice(&plainbytes[4..4+l]).unwrap();
  assert_eq!(hello["caps"],json!(["remote","speed",FEED_CAP]));assert_eq!(plain(&plainbytes[4+l..])["t"],"queue");
  let queue=tv_cipher.seal(&frame(&json!({"t":"queue","queue":1,"first":2,"items":[{"id":"fixture","title":"Synthetic","artists":[]}]})));
  let r=c.feed(&queue).unwrap();assert_eq!(r["events"][0]["items"][0]["id"],"fixture");
  let mut raw=output(c.command(json!({"k":"jump","index":2,"id":"fixture"})).unwrap());let mut bytes=vec![];tv_cipher.open(&mut raw,&mut bytes).unwrap();
  let jump=plain(&bytes);assert_eq!(jump["k"],"jump");assert_eq!(jump["index"],2);assert_eq!(jump["id"],"fixture");
 }
}

#[cfg(test)]mod feed_tests{
 use super::*;
 fn fixture(n:u64)->Value{json!({"t":"home_metadata","n":n,"status":"ok","revision":"opaque","shelves":[{"title":"Fixture","kind":"songs","rows":4,"items":[{"title":"Label","artist":"Artist","album":"Album"}]}]})}
 #[test]fn read_only_metadata_scope_and_bounds(){
  assert!(checked_feed(&fixture(1),1).is_some());assert!(checked_feed(&fixture(2),1).is_none());
  let mut bad=fixture(1);bad["shelves"][0]["items"][0]["url"]="https://invalid.example".into();assert!(checked_feed(&bad,1).is_none());
  let mut bad=fixture(1);bad["shelves"][0]["items"][0]["title"]="x".repeat(257).into();assert!(checked_feed(&bad,1).is_none());
  let denied=json!({"t":"home_metadata","n":1,"status":"logged_out"});assert_eq!(checked_feed(&denied,1).unwrap()["shelves"],json!([]));
 }
 #[test]fn encrypted_feed_cap_and_invalidation(){
  let mut c=Client::new(json!({"phone":"0011223344556677","code":"123456"})).unwrap();c.phase=Phase::Ready;c.preamble=true;c.cipher=Some(Cipher::with([1;32],[2;32]));
  assert!(c.command(json!({"k":"home_metadata"})).is_none());
  c.feed_cap=true;let mut tv=Cipher::with([2;32],[1;32]);
  let mut raw=dec(&c.command(json!({"k":"home_metadata"})).unwrap(),"out",1,1024).unwrap();let mut plain=vec![];tv.open(&mut raw,&mut plain).unwrap();
  let req:Value=serde_json::from_slice(&plain[4..]).unwrap();assert_eq!(req["t"],"home_metadata");assert_eq!(req["n"],1);
  let event=c.feed(&tv.seal(&frame(&fixture(1)))).unwrap();assert_eq!(event["events"][0]["shelves"][0]["items"][0]["title"],"Label");
  let _=c.command(json!({"k":"home_metadata"}));let event=c.feed(&tv.seal(&frame(&json!({"t":"home_metadata_invalidated"})))).unwrap();assert_eq!(event["events"][0]["t"],"home_metadata_invalidated");
  let stale=c.feed(&tv.seal(&frame(&fixture(2)))).unwrap();assert_eq!(stale["events"],json!([]));
 }
}
