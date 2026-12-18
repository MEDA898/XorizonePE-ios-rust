import SwiftUI
struct Project:Decodable,Identifiable {
    let project_id:String
    let title:String
    let description:String
    var id:String {project_id}
}
struct Results:Decodable {let hits:[Project]}
struct Catalog:View {
    @State var query=""
    @State var kind=0
    private let version="26.3"
    @State var hits:[Project]=[]
    @State var status="Выбери категорию и нажми «Найти»"
    @State var loading=false
    var body:some View {
        VStack(spacing:16) {
            Card {
                PanelHeading(title:"Поиск на Modrinth",icon:"magnifyingglass")
                HStack(spacing:8) {
                    ForEach(Array(["Текстуры","Шейдеры","Моды"].enumerated()),id:\.offset) { index, title in
                        Button { kind=index } label:{
                            Text(title).font(.footnote.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .frame(maxWidth:.infinity,minHeight:44)
                                .foregroundStyle(kind==index ? green : .white)
                                .background(kind==index ? green.opacity(0.16) : PanelLook.canvas,
                                            in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain).accessibilityAddTraits(kind==index ? .isSelected : [])
                    }
                }
                HStack(spacing:8) {
                    TextField("Название проекта",text:$query)
                        .padding(11).background(PanelLook.canvas,in:RoundedRectangle(cornerRadius:8))
                        .submitLabel(.search)
                        .onSubmit { if !loading { Task {await search()} } }
                    Button("Найти"){Task {await search()}}
                        .buttonStyle(.borderedProminent).controlSize(.large)
                        .foregroundStyle(PanelLook.canvas)
                }
                Text("Фильтр: Java 26.3. Совместимость с Horizon проверяй на странице проекта.")
                    .font(.footnote).foregroundStyle(PanelLook.dim)
            }.disabled(loading)
            if loading {ProgressView("Загрузка каталога Modrinth…")}
            else if !status.isEmpty {Text(status).font(.footnote)}
            ForEach(hits){item in
                Card {
                    if let link=URL(string:"https://modrinth.com/project/"+item.id) {
                        Link(destination:link) {
                            HStack {
                                Text(item.title).font(.headline)
                                Spacer()
                                Image(systemName:"arrow.up.right").font(.caption.weight(.semibold))
                            }.foregroundStyle(green)
                        }
                    }
                    Text(item.description).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .onChange(of:kind){_,_ in clear()}
    }
    func clear(){hits=[];status="Нажми «Найти»"}
    @MainActor func search() async {
        loading=true
        defer {loading=false}
        hits=[]
        do {
            var url=URLComponents(string:"https://api.modrinth.com/v2/search")!
            let type=["resourcepack","shader","mod"][kind]
            let filters=[["project_type:"+type],["versions:"+version],["open_source:true"]]
            let data=try JSONEncoder().encode(filters)
            url.queryItems=[URLQueryItem(name:"query",value:query),URLQueryItem(name:"facets",value:String(decoding:data,as:UTF8.self))]
            guard let endpoint=url.url else {throw URLError(.badURL)}
            var request=URLRequest(url:endpoint)
            request.setValue("HorizonPE/0.21.1 (github.com/MEDA898/voxel-ios-rust)",forHTTPHeaderField:"User-Agent")
            let (response,meta)=try await URLSession.shared.data(for:request)
            guard (meta as? HTTPURLResponse)?.statusCode==200 else {throw URLError(.badServerResponse)}
            hits=try JSONDecoder().decode(Results.self,from:response).hits
            status=hits.isEmpty ? "Ничего не найдено":""
        } catch {status=error.localizedDescription}
    }
}
