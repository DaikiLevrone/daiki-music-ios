import AuthenticationServices
import CryptoKit
import Security
import UIKit
import Foundation
import Combine

@MainActor final class GoogleAccount: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published private(set) var connected = false
    @Published private(set) var loading = false
    @Published var error: String?
    private let library: MusicLibrary
    private var web: ASWebAuthenticationSession?
    private var generation=UUID()
    private var access: String?
    private var expires=Date.distantPast
    private let scope="https://www.googleapis.com/auth/youtube.readonly"
    private let service="app.daiki.music.ios.oauth"
    private let account="google"
    private var client: String? {
        guard let value=Bundle.main.object(forInfoDictionaryKey:"GoogleClientID") as? String,value.hasSuffix(".apps.googleusercontent.com"),!value.hasPrefix("UNCONFIGURED") else{return nil}
        return value
    }
    init(library:MusicLibrary){self.library=library;super.init()}
    func presentationAnchor(for session:ASWebAuthenticationSession)->ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap{$0 as? UIWindowScene}.flatMap(\.windows).first(where:\.isKeyWindow) ?? ASPresentationAnchor()
    }
    private func getRefresh()->String?{
        let q:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account,kSecReturnData as String:true,kSecMatchLimit as String:kSecMatchLimitOne]
        var result:CFTypeRef?;guard SecItemCopyMatching(q as CFDictionary,&result)==errSecSuccess,let data=result as? Data else{return nil}
        return String(data:data,encoding:.utf8)
    }
    private func saveRefresh(_ refresh:String)throws{
        let match:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account]
        SecItemDelete(match as CFDictionary)
        var q=match;q[kSecValueData as String]=Data(refresh.utf8);q[kSecAttrAccessible as String]=kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary,nil)==errSecSuccess else{throw Failure("No se pudo guardar la cuenta en el llavero")}
    }
    func logout(){
        generation=UUID();web?.cancel();web=nil;access=nil;expires = .distantPast;connected=false;loading=false
        SecItemDelete([kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account] as CFDictionary)
        library.clearAccount()
    }
    private struct Failure:LocalizedError { var msg:String;init(_ msg:String){self.msg=msg};var errorDescription:String?{msg} }
    private func base64url(_ data:Data)->String{data.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")}
    private func random()->String { var bytes=[UInt8](repeating:0,count:32);for i in bytes.indices{bytes[i]=UInt8.random(in:0...255)};return base64url(Data(bytes)) }
    func signIn(){
        guard !loading,let client else{error="Falta registrar el cliente OAuth de iOS para Daiki Music en Google Cloud.";return}
        loading=true;let g=UUID();generation=g
        let scheme=client.components(separatedBy:".").reversed().joined(separator:".")
        let redirect=scheme+":/oauthredirect";let verifier=random();let state=random()
        let challenge=base64url(Data(SHA256.hash(data:Data(verifier.utf8))))
        var u=URLComponents(string:"https://accounts.google.com/o/oauth2/v2/auth")!
        u.queryItems=[URLQueryItem(name:"client_id",value:client),URLQueryItem(name:"redirect_uri",value:redirect),URLQueryItem(name:"response_type",value:"code"),URLQueryItem(name:"scope",value:scope),URLQueryItem(name:"state",value:state),URLQueryItem(name:"code_challenge",value:challenge),URLQueryItem(name:"code_challenge_method",value:"S256"),URLQueryItem(name:"access_type",value:"offline"),URLQueryItem(name:"prompt",value:"consent")]
        let session=ASWebAuthenticationSession(url:u.url!,callbackURLScheme:scheme){[weak self] callback,err in
            Task{@MainActor in
                guard let self,self.generation==g else{return}
                self.web=nil
                if let err{self.error=err.localizedDescription;self.loading=false;return}
                guard let callback,let fields=URLComponents(url:callback,resolvingAgainstBaseURL:false)?.queryItems,fields.first(where:{$0.name=="state"})?.value==state,let code=fields.first(where:{$0.name=="code"})?.value else{self.error="Autorización cancelada o no válida";self.loading=false;return}
                do{
                    let payload=try await self.token(["client_id":client,"redirect_uri":redirect,"code":code,"code_verifier":verifier,"grant_type":"authorization_code"])
                    guard self.generation==g else{return}
                    if let refresh=payload.refresh_token{try self.saveRefresh(refresh)}
                    else if self.getRefresh()==nil{throw Failure("Google no devolvió autorización renovable")}
                    self.apply(payload);try await self.refreshLibrary(g:g)
                }catch{if self.generation==g{self.error=error.localizedDescription;self.loading=false}}
            }
        }
        session.presentationContextProvider=self;session.prefersEphemeralWebBrowserSession=false;web=session
        if !session.start(){loading=false;error="No se pudo abrir Google"}
    }
    private struct TokenResponse:Decodable{let access_token:String;let expires_in:Int;let refresh_token:String?;let scope:String?}
    private func token(_ values:[String:String]) async throws -> TokenResponse{
        var request=URLRequest(url:URL(string:"https://oauth2.googleapis.com/token")!);request.httpMethod="POST";request.timeoutInterval=20
        var form=URLComponents();form.queryItems=values.map{URLQueryItem(name:$0.key,value:$0.value)}
        request.httpBody=form.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B").data(using:.utf8)
        request.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        let (data,response)=try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode==200 else{throw Failure("Google rechazó la autorización")}
        let token=try JSONDecoder().decode(TokenResponse.self,from:data)
        if let granted=token.scope,!granted.split(separator:" ").contains(Substring(scope)){throw Failure("YouTube no concedió permiso de lectura")}
        return token
    }
    private func apply(_ t:TokenResponse){access=t.access_token;expires=Date().addingTimeInterval(Double(t.expires_in)-60);connected=true}
    private func bearer() async throws -> String{
        if let access,expires>Date(){return access}
        guard let client,let refresh=getRefresh() else{throw Failure("Conecta tu cuenta de Google")}
        let g=generation
        let t=try await token(["client_id":client,"refresh_token":refresh,"grant_type":"refresh_token"])
        guard generation==g else{throw Failure("Sesión cerrada")}
        apply(t);return t.access_token
    }
    private struct Thumbnails:Decodable {let medium: Thumb?;let high: Thumb?;struct Thumb:Decodable{let url:URL?}}
    private struct Snippet:Decodable {let title:String?;let channelTitle:String?;let videoOwnerChannelTitle:String?;let thumbnails:Thumbnails?;let resourceId:Resource?;struct Resource:Decodable{let videoId:String?}}
    private struct Item:Decodable{let id:String?;let snippet:Snippet?}
    private struct Page:Decodable{let nextPageToken:String?;let items:[Item]}
    private func pages(_ endpoint:String,_ query:[URLQueryItem],maxPages:Int=100) async throws->[Item] {
        var items:[Item]=[];var cursor:String?;var seen=Set<String>()
        let g=generation
        for _ in 0..<maxPages {
            guard g==generation else{throw Failure("Sesión cerrada")}
            let token=try await bearer();var u=URLComponents(string:"https://www.googleapis.com/youtube/v3/"+endpoint)!
            u.queryItems=query+[URLQueryItem(name:"maxResults",value:"50")]+(cursor.map{[URLQueryItem(name:"pageToken",value:$0)]} ?? [])
            var req=URLRequest(url:u.url!);req.timeoutInterval=20;req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
            let (data,res)=try await URLSession.shared.data(for:req)
            guard (res as? HTTPURLResponse)?.statusCode==200 else{throw Failure("YouTube Data API no respondió correctamente")}
            let page=try JSONDecoder().decode(Page.self,from:data);items+=page.items
            guard let next=page.nextPageToken,seen.insert(next).inserted else{break};cursor=next
        }
        return items
    }
    private func asTrack(_ item:Item)->MediaTrack?{
        guard let s=item.snippet,let id=s.resourceId?.videoId,id.count==11,let title=s.title,title != "Deleted video",title != "Private video" else{return nil}
        return MediaTrack(id:"yt:"+id,title:title,artist:s.videoOwnerChannelTitle ?? s.channelTitle ?? "",artwork:s.thumbnails?.high?.url ?? s.thumbnails?.medium?.url,source:.youtubeMetadata,externalURL:URL(string:"https://music.youtube.com/watch?v="+id))
    }
    func restore() async {
        guard getRefresh() != nil, !loading else{return}
        loading=true;do{try await refreshLibrary(g:generation)}catch{self.error=error.localizedDescription;loading=false}
    }
    private func refreshLibrary(g:UUID) async throws {
        let channel=try await pages("channels",[URLQueryItem(name:"part",value:"snippet"),URLQueryItem(name:"mine",value:"true")]).first?.snippet?.title ?? "Google"
        let lists=try await pages("playlists",[URLQueryItem(name:"part",value:"snippet"),URLQueryItem(name:"mine",value:"true")])
        guard generation==g else{return}
        var mapped=lists.compactMap{item->MusicPlaylist? in guard let id=item.id,let title=item.snippet?.title else{return nil};return MusicPlaylist(id:id,name:title,tracks:[])}
        library.replaceAccount(name:channel,lists:mapped);connected=true
        // Only metadata from the user's account; no copying protected audio or cookies.
        for i in mapped.indices.prefix(20){
            if generation != g{return}
            let content=try? await pages("playlistItems",[URLQueryItem(name:"part",value:"snippet"),URLQueryItem(name:"playlistId",value:mapped[i].id)],maxPages:1)
            mapped[i].tracks=content?.compactMap(asTrack) ?? []
            if generation==g{library.replaceAccount(name:channel,lists:mapped)}
        }
        if generation==g{loading=false}
    }
    func loadPlaylist(_ id:String) async{
        let g=generation
        do{
            let result=try await pages("playlistItems",[URLQueryItem(name:"part",value:"snippet"),URLQueryItem(name:"playlistId",value:id)])
            guard generation==g else{return};var lists=library.playlists
            if let i=lists.firstIndex(where:{$0.id==id}){lists[i].tracks=result.compactMap(asTrack);library.replaceAccount(name:library.accountName,lists:lists)}
        }catch{if generation==g{self.error=error.localizedDescription}}
    }
}
