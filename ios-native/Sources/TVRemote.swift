
import SwiftUI
import Network
import Security
import Foundation

private struct TVPair:Codable {let phone:String;let desktop:String;let key:String}
private enum TVPairStore {
 static func load()->TVPair? {
  let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"app.daiki.music.aerilink",kSecAttrAccount as String:"tv",kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]
  var data:CFTypeRef?
  guard SecItemCopyMatching(q as CFDictionary,&data)==errSecSuccess,let bytes=data as? Data else{return nil}
  return try? JSONDecoder().decode(TVPair.self,from:bytes)
 }
 static func save(_ pair:TVPair)->Bool {
  guard let bytes=try? JSONEncoder().encode(pair)else{return false}
  let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"app.daiki.music.aerilink",kSecAttrAccount as String:"tv"]
  let attrs:[String:Any]=[kSecValueData as String:bytes,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
  let status=SecItemUpdate(q as CFDictionary,attrs as CFDictionary)
  if status==errSecItemNotFound {return SecItemAdd(q.merging(attrs){_,b in b} as CFDictionary,nil)==errSecSuccess}
  return status==errSecSuccess
 }
 static func forget(){SecItemDelete([kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"app.daiki.music.aerilink",kSecAttrAccount as String:"tv"] as CFDictionary)}
}
struct TVRemoteTrack:Identifiable {let id:String;let title:String;let artist:String;let index:Int}
@MainActor final class TVRemoteModel:ObservableObject {
 @Published var devices:[NWEndpoint]=[]
 @Published var status="Busca tu Apple TV"
 @Published var connected=false
 @Published var title="Sin reproducci?n"
 @Published var artist=""
 @Published var playing=false
 @Published var elapsed=0.0
 @Published var duration=0.0
 @Published var queue:[TVRemoteTrack]=[]
 @Published var saved=TVPairStore.load() != nil
 @Published private(set) var feed=TVFeedSession()
 @Published private(set) var feedCap=false
 private var feedExpiry:Task<Void,Never>?
 private var browser:NWBrowser?
 private var connection:NWConnection?
 private var core:UnsafeMutableRawPointer?
 private var endpoint:NWEndpoint?
 private var pairPhone=""
 private var revision=UUID()
 private var queueRevision:String=""
 private var deadline:Task<Void,Never>?
 private var lastTick=Date()
 private let work=DispatchQueue(label:"daiki.aerilink.network")
 func discover(){
  guard browser==nil else{return}
  let b=NWBrowser(for:.bonjour(type:"_aeri._tcp",domain:"local."),using:.tcp);browser=b
  b.browseResultsChangedHandler={ [weak self] results,_ in Task{@MainActor in self?.devices=results.map(\.endpoint).sorted{$0.debugDescription<$1.debugDescription}}}
  b.stateUpdateHandler={ [weak self] state in Task{@MainActor in
   switch state{case .failed:self?.status="No se pudo buscar en la red local";case .waiting:self?.status="Permite el acceso a la red local";default:break}
  }}
  b.start(queue:work)
 }
 func stop(){disconnect();browser?.cancel();browser=nil}
 func leaveRemotePage(){if !feed.enabled{stop()}}
 func setFeedEnabled(_ enabled:Bool){feed.setEnabled(enabled);feedExpiry?.cancel();if enabled{refreshFeed()}}
 func refreshFeed(){guard connected,feedCap,feed.enabled else{return};process(["op":"command","k":"home_metadata"])}
 func clearFeedForAccountChange(){feed.setEnabled(false);feedExpiry?.cancel()}
 func suspendFeed(){if feed.enabled{feed.setEnabled(false);stop()}}
 private func receiveFeed(_ e:[String:Any]){
  feed.receive(e,now:Date());feedExpiry?.cancel()
  feedExpiry=Task{[weak self] in try? await Task.sleep(nanoseconds:60_000_000_000);guard !Task.isCancelled,let self else{return};self.feed.expire(now:Date())}
 }
 func forget(){disconnect();TVPairStore.forget();saved=false;status="Vinculaci?n eliminada del iPhone"}
 func connect(_ endpoint:NWEndpoint,code:String?){
  disconnect();self.endpoint=endpoint
  var request:[String:Any]=[:]
  if let code{guard code.count==6,code.allSatisfy(\.isNumber)else{status="Introduce seis d?gitos";return}
   pairPhone=String(UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased().prefix(16))
   request=["phone":pairPhone,"code":code]
  }else{guard let pair=TVPairStore.load()else{status="Vincula primero";return};pairPhone=pair.phone;request=["phone":pair.phone,"desktop":pair.desktop,"key":pair.key]}
  guard let bytes=try? JSONSerialization.data(withJSONObject:request),let text=String(data:bytes,encoding:.utf8),let c=text.withCString({aeri_link_new($0)})else{status="No se pudo iniciar el enlace";return}
  core=c;status="Conectando?";let token=revision
  let conn=NWConnection(to:endpoint,using:.tcp);connection=conn
  conn.stateUpdateHandler={[weak self] state in Task{@MainActor in
   guard let self,self.revision==token else{return}
   switch state{case .ready:self.process(["op":"begin"]);self.receive(token);case .failed:self.fail("No se pudo conectar");case .cancelled:break;case .waiting:self.status="Esperando la red local";default:break}
  }}
  conn.start(queue:work)
  deadline=Task{[weak self] in try? await Task.sleep(nanoseconds:15_000_000_000);guard !Task.isCancelled,let self,self.revision==token,!self.connected else{return};self.fail("La vinculaci?n o conexi?n no se confirm?")}
 }
 func disconnect(){
  revision=UUID();deadline?.cancel();deadline=nil;connection?.cancel();connection=nil;feed.setEnabled(false);feedCap=false;feedExpiry?.cancel()
  if let core {aeri_link_free(core)};core=nil;connected=false;queue=[];queueRevision="";title="Sin reproducci?n";artist="";playing=false;elapsed=0;duration=0
 }
 private func fail(_ reason:String){disconnect();status=reason}
 private func receive(_ token:UUID){
  connection?.receive(minimumIncompleteLength:1,maximumLength:65536){[weak self] data,_,complete,error in Task{@MainActor in
   guard let self,self.revision==token else{return}
   if let data,!data.isEmpty{self.process(["op":"feed","bytes":data.base64EncodedString()])}
   guard self.revision==token else{return}
   if complete||error != nil{self.fail("Apple TV desconectado");return}
   self.receive(token)
  }}
 }
 private func process(_ request:[String:Any]){
  guard let core,let data=try? JSONSerialization.data(withJSONObject:request),let text=String(data:data,encoding:.utf8),
  let pointer=text.withCString({aeri_link_io(core,$0)}) else{fail("Enlace no confirmado o mensaje inv?lido");return}
  let result=Data(String(cString:pointer).utf8);aeri_string_free(pointer)
  guard let object=(try? JSONSerialization.jsonObject(with:result)) as? [String:Any]else{fail("Respuesta inv?lida");return}
  if let out=object["out"] as? String,let bytes=Data(base64Encoded:out),!bytes.isEmpty{
   let token=revision;connection?.send(content:bytes,completion:.contentProcessed{[weak self] error in if error != nil{Task{@MainActor in if self?.revision==token{self?.fail("No se pudo enviar")}}}})
  }
  for event in object["events"] as? [[String:Any]] ?? []{apply(event)}
 }
 private func apply(_ e:[String:Any]){
  switch e["t"] as? String {
  case "paired":
   guard let desktop=e["desktop"] as? String,let key=e["key"] as? String,let endpoint,TVPairStore.save(TVPair(phone:pairPhone,desktop:desktop,key:key))else{fail("No se guard? la vinculaci?n");return}
   saved=true;connect(endpoint,code:nil)
  case "connected":connected=true;deadline?.cancel();status="Conectado a \(e["name"] as? String ?? "Apple TV")";feedCap=e["feedMeta"] as? Bool ?? false
  case "home_metadata":receiveFeed(e)
  case "home_metadata_invalidated":feed.invalidate();feedExpiry?.cancel()
  case "state":
   let t=e["track"] as? [String:Any];title=t?["title"] as? String ?? "Sin reproducci?n"
   artist=(t?["artists"] as? [[String:Any]] ?? []).compactMap{$0["name"] as? String}.joined(separator:", ")
   playing=e["playing"] as? Bool ?? false;duration=(e["dur"] as? NSNumber)?.doubleValue ?? 0;duration/=1000
   elapsed=((e["pos"] as? NSNumber)?.doubleValue ?? 0)/1000;lastTick=Date()
   let q=(e["queue"] as? NSNumber)?.stringValue ?? ""
   if q != queueRevision {queueRevision=q;command("queue")}
  case "tick":elapsed=((e["pos"] as? NSNumber)?.doubleValue ?? 0)/1000;lastTick=Date()
  case "queue":
   let first=(e["first"] as? NSNumber)?.intValue ?? 0
   queue=(e["items"] as? [[String:Any]] ?? []).enumerated().compactMap{offset,t in
    guard let id=t["id"] as? String,let title=t["title"] as? String else{return nil}
    return TVRemoteTrack(id:id,title:title,artist:(t["artists"] as? [[String:Any]] ?? []).compactMap{$0["name"] as? String}.joined(separator:", "),index:first+offset)
   }
  case "no":status="Apple TV no acept? el comando"
  default:break
  }
 }
 func command(_ kind:String,index:Int?=nil,id:String?=nil,seconds:Double?=nil){
  guard connected else{return};var req:[String:Any]=["op":"command","k":kind]
  if let index{req["index"]=index};if let id{req["id"]=id};if let seconds,seconds.isFinite{req["pos"]=Int(max(0,min(seconds,604800))*1000)}
  process(req)
 }
 func position(at now:Date)->Double{min(duration,max(0,elapsed+(playing ? max(0,now.timeIntervalSince(lastTick)):0)))}
}
struct TVRemotePage:View {
 @EnvironmentObject private var model:TVRemoteModel
 @State private var selection:NWEndpoint?
 @State private var code=""
 @State private var slider:Double?
 @Environment(\.dismiss) var dismiss
 var body:some View {NavigationStack{
  List{
   Section("Apple TV"){Text(model.status).foregroundStyle(.secondary)
    if !model.connected{ForEach(model.devices,id:\.self){device in Button{selection=device}label:{HStack{Image(systemName:"appletv");Text(device.debugDescription);Spacer();if selection==device{Image(systemName:"checkmark")}}}}
    if let selection{if model.saved{Button("Conectar con vinculaci?n guardada"){model.connect(selection,code:nil)}}
     TextField("C?digo de 6 d?gitos",text:$code).keyboardType(.numberPad)
     Button("Vincular con Apple TV"){model.connect(selection,code:code);code=""}.disabled(code.count != 6)
    }
    Text("Activa Daiki Link en el Apple TV y selecciona el c?digo de vinculaci?n. No se transmite audio al iPhone.").font(.footnote)
    }else{
     Text(model.title).font(.title2.bold());Text(model.artist).foregroundStyle(.secondary)
     TimelineView(.periodic(from:.now,by:0.25)){context in
      Slider(value:Binding(get:{slider ?? model.position(at:context.date)},set:{slider=$0}),in:0...max(1,model.duration)){editing in if !editing,let seconds=slider{model.command("seek",seconds:seconds);slider=nil}}.disabled(model.duration<=0)
     }
     HStack {Spacer();Button{model.command("prev")}label:{Image(systemName:"backward.fill")};Spacer();Button{model.command(model.playing ? "pause":"play")}label:{Image(systemName:model.playing ? "pause.fill":"play.fill")};Spacer();Button{model.command("next")}label:{Image(systemName:"forward.fill")};Spacer()}.font(.title2).buttonStyle(.borderless)
    }
   }
   if model.connected{Section("Cola del Apple TV"){ForEach(model.queue.indices,id:\.self){index in let track=model.queue[index];Button{model.command("jump",index:track.index,id:track.id)}label:{VStack(alignment:.leading){Text(track.title);Text(track.artist).font(.caption).foregroundStyle(.secondary)}}}}}
   if model.connected && model.feedCap{Section("Recomendaciones del Apple TV"){
    Toggle("Mostrar en Inicio",isOn:Binding(get:{model.feed.enabled},set:{model.setFeedEnabled($0)}))
    Text("El Apple TV debe permitir este iPhone. Solo metadatos, sin audio ni acceso a la cuenta.").font(.footnote)
    if model.feed.enabled{Button("Actualizar recomendaciones"){model.refreshFeed()}}
   }}
   if model.saved{Button("Olvidar vinculaci?n",role:.destructive){model.forget()}}
  }.navigationTitle("Control Apple TV").toolbar{ToolbarItem(placement:.confirmationAction){Button("Listo"){dismiss()}}}
 }.onAppear{model.discover()}.onDisappear{model.leaveRemotePage()}}
}
