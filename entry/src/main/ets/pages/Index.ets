import { common } from '@kit.AbilityKit';
import { Article, Feed, Snapshot, createDefaultSnapshot, createDemoSnapshot } from '../models/Models';
import { mergeArticles, visibleArticles } from '../core/Library';
import { normalizeFeedUrl, requireHttpsUrl, normalizeAiBaseUrl } from '../core/Urls';
import { LibraryRepository } from '../services/LibraryRepository';
import { SecretVault } from '../services/SecretVault';
import { FeedService } from '../services/FeedService';
import { AiService } from '../services/AiService';
import { GlassTheme } from '../components/GlassTheme';

@Entry
@Component
struct Index {
  @State library: Snapshot = createDefaultSnapshot();
  @State tab: number = 0;
  @State query: string = '';
  @State unreadOnly: boolean = false;
  @State selectedFeed: string = '';
  @State selectedArticle: string = '';
  @State busy: boolean = false;
  @State loaded: boolean = false;
  @State writable: boolean = true;
  @State demo: boolean = false;
  @State notice: string = '';
  @State feedUrl: string = '';
  @State feedName: string = '';
  @State baseUrl: string = 'https://api.openai.com/v1';
  @State keyInput: string = '';
  @State translationModel: string = '';
  @State summaryModel: string = '';
  @State targetLanguage: string = '简体中文';
  @State models: string[] = [];
  @State hasKey: boolean = false;
  @State aiProgress: string = '';
  @State visibleLimit: number = 40;
  private repository: LibraryRepository | undefined = undefined;
  private vault: SecretVault | undefined = undefined;
  private aiService: AiService | undefined = undefined;
  private feedService: FeedService = new FeedService();
  private closed: boolean = false;
  private generation: number = 0;

  aboutToAppear(): void {
    this.closed = false;
    this.initialize();
  }

  aboutToDisappear(): void { this.closed = true; this.generation++; }

  onBackPress(): boolean {
    if (this.selectedArticle.length > 0) {
      this.selectedArticle = '';
      return true;
    }
    if (this.selectedFeed.length > 0) {
      this.selectedFeed = '';
      return true;
    }
    if (this.tab !== 0) { this.tab = 0; return true; }
    return false;
  }

  private async initialize(): Promise<void> {
    const generation = ++this.generation;
    this.loaded = false;
    this.writable = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.repository = new LibraryRepository(context);
      this.vault = new SecretVault(context);
      this.aiService = new AiService(this.vault);
      const snapshot = await this.repository.load();
      if (this.closed || generation !== this.generation) { return; }
      this.library = snapshot;
      this.populateSettings();
      try {
        const hasKey = (await this.vault.read()).length > 0;
        if (!this.closed && generation === this.generation) { this.hasKey = hasKey; }
      } catch (error) {
        if (generation === this.generation) { this.showError(error as Error); }
      }
    } catch (error) {
      if (!this.closed && generation === this.generation) {
        this.writable = false;
        this.showError(error as Error);
      }
    } finally {
      if (!this.closed && generation === this.generation) { this.loaded = true; }
    }
  }

  private populateSettings(): void {
    this.baseUrl = this.library.ai.baseUrl;
    this.translationModel = this.library.ai.translationModel;
    this.summaryModel = this.library.ai.summaryModel;
    this.targetLanguage = this.library.ai.targetLanguage;
  }

  private cloneLibrary(): Snapshot { return JSON.parse(JSON.stringify(this.library)) as Snapshot; }

  private async persist(next: Snapshot): Promise<void> {
    if (this.demo) { this.library = next; return; }
    if (!this.loaded || !this.writable || this.repository === undefined) { throw new Error('本地存储尚不可用，请重新启动后重试。'); }
    const previousBusy = this.busy;
    this.busy = true;
    try {
      await this.repository.save(next);
      if (!this.closed) { this.library = next; }
    } finally { this.busy = previousBusy; }
  }

  private showError(error: Error): void {
    if (!this.closed) { this.notice = error.message || '操作失败，请稍后重试。'; }
  }

  private async startDemo(): Promise<void> {
    if (!this.loaded || this.busy) { return; }
    this.demo = true;
    this.library = createDemoSnapshot();
    this.notice = '演示模式 · 示例内容不会写入你的阅读库';
  }

  private async endDemo(): Promise<void> {
    if (this.busy) { return; }
    this.loaded = false;
    this.busy = true;
    this.demo = false;
    this.selectedArticle = '';
    this.selectedFeed = '';
    this.query = '';
    this.notice = '';
    try { await this.initialize(); }
    finally { this.busy = false; }
  }

  private articles(): Article[] {
    return visibleArticles(this.library.articles, this.query, this.unreadOnly, this.tab === 2, this.selectedFeed);
  }

  private currentArticle(): Article | undefined {
    return this.library.articles.find((article: Article) => article.id === this.selectedArticle);
  }

  private unreadCount(): number { return this.library.articles.filter((article: Article) => !article.read).length; }

  private async openArticle(article: Article): Promise<void> {
    if (this.busy) { return; }
    this.selectedArticle = article.id;
    if (article.read) { return; }
    const next = this.cloneLibrary();
    const target = next.articles.find((item: Article) => item.id === article.id);
    if (target !== undefined) {
      target.read = true;
      try { await this.persist(next); } catch (error) { this.showError(error as Error); }
    }
  }

  private async toggleStar(article: Article): Promise<void> {
    if (this.busy) { return; }
    const next = this.cloneLibrary();
    const target = next.articles.find((item: Article) => item.id === article.id);
    if (target !== undefined) {
      const orphan = !next.feeds.some((feed: Feed) => feed.id === target.feedId);
      if (target.starred && orphan) {
        next.articles = next.articles.filter((item: Article) => item.id !== target.id);
      } else { target.starred = !target.starred; }
      try {
        await this.persist(next);
        if (orphan) { this.selectedArticle = ''; this.notice = '已取消收藏；该订阅已移除，文章也已从本地移除。'; }
      } catch (error) { this.showError(error as Error); }
    }
  }

  private async addFeed(): Promise<void> {
    if (this.busy || !this.loaded || !this.writable || this.demo) { return; }
    this.busy = true;
    this.notice = '正在读取订阅源…';
    try {
      const url = normalizeFeedUrl(this.feedUrl);
      if (this.library.feeds.some((item: Feed) => item.url === url)) { throw new Error('这个订阅源已经添加过了。'); }
      if (this.library.feeds.length >= 200) { throw new Error('最多保存 200 个订阅源，请先移除不再阅读的订阅。'); }
      const feed: Feed = { id: 'feed-' + Date.now().toString(36), url: url, title: this.feedName.trim() || '新订阅', color: '#6F9D92' };
      const parsed = await this.feedService.fetch(feed);
      feed.title = this.feedName.trim() || parsed.title || feed.title;
      parsed.articles.forEach((article: Article) => { article.feedTitle = feed.title; });
      const next = this.cloneLibrary();
      next.feeds.push(feed);
      next.articles = mergeArticles(next.articles, parsed.articles, 1200);
      await this.persist(next);
      this.feedUrl = '';
      this.feedName = '';
      this.notice = '已添加「' + feed.title + '」· ' + parsed.articles.length.toString() + ' 篇文章';
    } catch (error) { this.showError(error as Error); }
    finally { this.busy = false; }
  }

  private async refreshFeeds(): Promise<void> {
    if (this.busy || !this.loaded || !this.writable || this.demo) { return; }
    if (this.library.feeds.length === 0) { this.tab = 1; this.notice = '先添加一个 HTTPS RSS 或 Atom 订阅源。'; return; }
    this.busy = true;
    let succeeded = 0;
    let failed = 0;
    let firstError = '';
    try {
      const next = this.cloneLibrary();
      for (let index = 0; index < next.feeds.length; index++) {
        if (this.closed) { return; }
        const feed = next.feeds[index];
        this.notice = '刷新 ' + (index + 1).toString() + '/' + next.feeds.length.toString() + ' · ' + feed.title;
        try {
          const parsed = await this.feedService.fetch(feed);
          next.articles = mergeArticles(next.articles, parsed.articles, 1200);
          succeeded++;
        } catch (error) { failed++; if (firstError.length === 0) { firstError = (error as Error).message; } }
      }
      if (succeeded > 0) { await this.persist(next); }
      this.notice = '刷新完成 · 成功 ' + succeeded.toString() + ' 个' + (failed > 0 ? '，失败 ' + failed.toString() + ' 个：' + firstError : '');
    } catch (error) { this.showError(error as Error); }
    finally { this.busy = false; }
  }

  private removeFeed(feed: Feed): void {
    if (this.busy || this.demo) { return; }
    AlertDialog.show({
      title: '移除「' + feed.title + '」？',
      message: '同时移除该订阅的未收藏文章，收藏的文章会保留在本地。',
      primaryButton: { value: '保留', action: () => {} },
      secondaryButton: { value: '移除订阅', action: () => { this.confirmRemoveFeed(feed); } }
    });
  }

  private async confirmRemoveFeed(feed: Feed): Promise<void> {
    if (this.busy || this.demo || !this.loaded || !this.writable) { return; }
    const next = this.cloneLibrary();
    next.feeds = next.feeds.filter((item: Feed) => item.id !== feed.id);
    next.articles = next.articles.filter((article: Article) => article.feedId !== feed.id || article.starred);
    try { await this.persist(next); this.notice = '订阅已移除，收藏已保留。'; }
    catch (error) { this.showError(error as Error); }
  }

  private async saveSettings(): Promise<void> {
    if (this.busy || this.demo) { return; }
    try {
      const next = this.cloneLibrary();
      next.ai.baseUrl = normalizeAiBaseUrl(this.baseUrl);
      next.ai.translationModel = this.translationModel.trim();
      next.ai.summaryModel = this.summaryModel.trim();
      next.ai.targetLanguage = this.targetLanguage.trim() || '简体中文';
      await this.persist(next);
      this.populateSettings();
      this.notice = '模型设置已保存。阅读内容只在你点击 AI 操作时发送。';
    } catch (error) { this.showError(error as Error); }
  }

  private async saveKey(): Promise<void> {
    if (this.vault === undefined || this.busy || this.demo) { return; }
    this.busy = true;
    try {
      if (this.keyInput.trim().length === 0) { throw new Error('先输入 API Key。'); }
      await this.vault.write(this.keyInput.trim());
      this.keyInput = '';
      this.hasKey = true;
      this.notice = 'API Key 已保存到系统安全资产库。';
    } catch (error) { this.showError(error as Error); }
    finally { this.busy = false; }
  }

  private async clearKey(): Promise<void> {
    if (this.vault === undefined || this.busy || this.demo) { return; }
    this.busy = true;
    try { await this.vault.clear(); this.hasKey = false; this.keyInput = ''; this.notice = 'API Key 已移除。'; }
    catch (error) { this.showError(error as Error); }
    finally { this.busy = false; }
  }

  private async loadModels(): Promise<void> {
    if (this.aiService === undefined || this.busy || this.demo) { return; }
    this.busy = true;
    this.notice = '正在读取模型列表…';
    try {
      const settings = this.cloneLibrary().ai;
      settings.baseUrl = normalizeAiBaseUrl(this.baseUrl);
      this.models = await this.aiService.models(settings);
      this.notice = '已读取 ' + this.models.length.toString() + ' 个模型，点击下方模型分别选择用途。';
    } catch (error) { this.showError(error as Error); }
    finally { this.busy = false; }
  }

  private chooseModel(model: string): void {
    AlertDialog.show({
      title: model,
      message: '选择这个模型的用途，之后点击「保存模型设置」。',
      primaryButton: { value: '用于翻译', action: () => { this.translationModel = model; } },
      secondaryButton: { value: '用于总结', action: () => { this.summaryModel = model; } }
    });
  }

  private async runAi(translate: boolean): Promise<void> {
    const article = this.currentArticle();
    if (this.busy || !this.loaded || !this.writable || article === undefined || this.aiService === undefined) { return; }
    if (this.demo) { this.notice = '演示模式不发送网络请求。返回阅读库，添加订阅并配置模型后可使用 AI。'; return; }
    if (!this.hasKey) { this.notice = '请先在「设置」保存自己的 API Key 和模型。'; return; }
    this.busy = true;
    this.aiProgress = translate ? '正在逐段翻译…' : '正在生成摘要…';
    try {
      const next = this.cloneLibrary();
      const target = next.articles.find((item: Article) => item.id === article.id);
      if (target === undefined) { return; }
      if (translate) {
        target.translations = await this.aiService.translate(article, next.ai, (done: number, total: number) => {
          this.aiProgress = '正在翻译 ' + done.toString() + '/' + total.toString() + ' 段';
        });
      } else { target.summary = await this.aiService.summarize(article, next.ai); }
      await this.persist(next);
      this.notice = translate ? '双语正文已保存，可离线阅读。' : 'AI 摘要已保存。';
    } catch (error) { this.showError(error as Error); }
    finally { this.busy = false; this.aiProgress = ''; }
  }

  private async changeAppearance(dark: boolean, opaque: boolean, fontSize: number): Promise<void> {
    if (this.busy) { return; }
    const next = this.cloneLibrary();
    next.reader.darkMode = dark;
    next.reader.reduceTransparency = opaque;
    next.reader.fontSize = fontSize;
    try { await this.persist(next); } catch (error) { this.showError(error as Error); }
  }

  private async openOriginal(article: Article): Promise<void> {
    try {
      const url = requireHttpsUrl(article.url);
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await context.startAbility({ action: 'ohos.want.action.viewData', uri: url, entities: ['entity.system.browsable'] });
    } catch (error) { this.notice = '无法打开原文链接，请检查系统浏览器与链接。'; }
  }

  private dateLabel(timestamp: number): string {
    if (timestamp === 0) { return '时间未知'; }
    const date = new Date(timestamp);
    return (date.getMonth() + 1).toString() + '月' + date.getDate().toString() + '日';
  }

  private textColor(): string { return GlassTheme.text(this.library.reader.darkMode); }
  private secondaryColor(): string { return GlassTheme.secondary(this.library.reader.darkMode); }
  private accentColor(): string { return GlassTheme.accent(this.library.reader.darkMode); }
  private surfaceColor(): string { return GlassTheme.surface(this.library.reader.darkMode, this.library.reader.reduceTransparency); }
  private blurStyle(): BlurStyle { return this.library.reader.reduceTransparency ? BlurStyle.NONE : BlurStyle.COMPONENT_THIN; }

  @Builder
  private backdrop() {
    Stack() {
      Column().width('100%').height('100%').backgroundColor(GlassTheme.background(this.library.reader.darkMode))
      Circle().width(330).height(330).fill(this.library.reader.darkMode ? '#304F6861' : '#80D9EDE3')
        .blur(this.library.reader.reduceTransparency ? 0 : 62).position({ x: -130, y: 10 })
      Circle().width(300).height(300).fill(this.library.reader.darkMode ? '#303E3D72' : '#60C8C6F5')
        .blur(this.library.reader.reduceTransparency ? 0 : 65).position({ x: '45%', y: '39%' })
      Circle().width(210).height(210).fill(this.library.reader.darkMode ? '#203F5D72' : '#60F9DBC1')
        .blur(this.library.reader.reduceTransparency ? 0 : 55).position({ x: -35, y: '74%' })
    }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private pill(label: string, selected: boolean, action: () => void) {
    Button(label).fontSize(13).fontWeight(selected ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(selected ? this.accentColor() : this.secondaryColor())
      .backgroundColor(selected ? (this.library.reader.darkMode ? '#344E4A' : '#E0F0E9') : Color.Transparent)
      .borderRadius(20).height(40).padding({ left: 17, right: 17 }).onClick(action)
  }

  @Builder
  private header() {
    Row({ space: 12 }) {
      Column({ space: 3 }) {
        Text('RIPPLE READER').fontSize(10).letterSpacing(3).fontColor(this.accentColor()).fontWeight(FontWeight.Bold)
        Text(this.tab === 0 ? '留一点时间，给阅读' : this.tab === 1 ? '你的信息，自成涟漪' : this.tab === 2 ? '值得再读一次' : '让阅读合你心意')
          .fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.textColor())
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Button('↻').width(46).height(46).fontSize(25).fontColor(this.accentColor())
        .backgroundColor(this.surfaceColor()).backgroundBlurStyle(this.blurStyle())
        .border({ width: 1, color: GlassTheme.stroke(this.library.reader.darkMode) })
        .enabled(!this.busy && this.loaded && this.writable && !this.demo)
        .accessibilityText('刷新全部订阅').onClick(() => { this.refreshFeeds(); })
    }.width('100%').padding({ left: 24, right: 24, top: 18, bottom: 20 })
  }

  @Builder
  private messageBar() {
    if (this.notice.length > 0 || this.aiProgress.length > 0) {
      Row({ space: 9 }) {
        if (this.busy) { LoadingProgress().width(18).height(18).color(this.accentColor()) }
        Text(this.aiProgress.length > 0 ? this.aiProgress : this.notice).fontSize(12).fontColor(this.secondaryColor()).layoutWeight(1)
        if (!this.busy) {
          Button('关闭').fontSize(11).height(32).backgroundColor(Color.Transparent).fontColor(this.accentColor())
            .onClick(() => { this.notice = ''; })
        }
      }.padding(12).width('100%').backgroundColor(this.surfaceColor()).borderRadius(16)
        .margin({ bottom: 12 })
    }
  }

  @Builder
  private emptyState(saved: boolean) {
    Column({ space: 18 }) {
      Text(saved ? '◇' : '◌').fontSize(58).fontColor(this.accentColor())
      Text(saved ? '把喜欢的文章留在这里' : this.query.length > 0 || this.unreadOnly ? '没有符合筛选条件的文章' : '从一条订阅开始')
        .fontSize(21).fontWeight(FontWeight.Medium).fontColor(this.textColor()).textAlign(TextAlign.Center)
      Text(saved ? '打开文章，轻点收藏。正文和双语译文会保留在本地。' : '添加 RSS / Atom 地址，把分散的信息汇成一条安静的阅读流。')
        .fontSize(14).lineHeight(23).fontColor(this.secondaryColor()).textAlign(TextAlign.Center)
      if (!saved && this.library.feeds.length === 0) {
        Button('添加我的第一个订阅').backgroundColor(this.accentColor())
          .fontColor(this.library.reader.darkMode ? '#173A32' : '#FFFFFF').height(46)
          .onClick(() => { this.tab = 1; })
        Button('先看看原生界面').fontColor(this.accentColor()).backgroundColor(Color.Transparent)
          .onClick(() => { this.startDemo(); })
      }
    }.padding(28).width('100%').constraintSize({ minHeight: 300 })
      .justifyContent(FlexAlign.Center).backgroundColor(this.surfaceColor())
      .backgroundBlurStyle(this.blurStyle()).borderRadius(28)
      .border({ width: 1, color: GlassTheme.stroke(this.library.reader.darkMode) })
  }

  @Builder
  private articleCard(article: Article) {
    Column({ space: 11 }) {
      Row({ space: 8 }) {
        Circle().width(7).height(7).fill(article.read ? '#9AAEAF' : this.accentColor())
        Text(article.feedTitle).fontSize(12).fontColor(this.accentColor()).layoutWeight(1).maxLines(1)
        Text(this.dateLabel(article.publishedAt)).fontSize(11).fontColor(this.secondaryColor())
      }.width('100%')
      Text(article.title).fontSize(20).fontWeight(FontWeight.Medium).lineHeight(29)
        .fontColor(this.textColor()).maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      Text(article.paragraphs.length > 0 ? article.paragraphs[0] : '点开阅读正文').fontSize(13).lineHeight(22)
        .fontColor(this.secondaryColor()).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
      Row() {
        Text(article.translations.length > 0 ? '双语已缓存' : article.summary.length > 0 ? '摘要已缓存' : '离线可读')
          .fontSize(10).fontColor(this.secondaryColor())
        Blank()
        Text(article.starred ? '已收藏  ◈' : article.read ? '已读  ↗' : '开始阅读  ↗').fontSize(11).fontColor(this.accentColor())
      }.width('100%').margin({ top: 3 })
    }.alignItems(HorizontalAlign.Start).padding(22).width('100%')
      .backgroundColor(this.surfaceColor()).backgroundBlurStyle(this.blurStyle()).borderRadius(27)
      .border({ width: 1, color: GlassTheme.stroke(this.library.reader.darkMode) })
      .shadow({ radius: 20, color: '#082B4652', offsetY: 7 })
      .onClick(() => { this.openArticle(article); }).accessibilityText('阅读：' + article.title)
  }

  @Builder
  private readingList() {
    Column({ space: 15 }) {
      Row() {
        Text(this.demo ? '示例阅读库' : this.selectedFeed.length > 0 ? '当前订阅' : this.tab === 2 ? '我的收藏' : '今日阅读')
          .fontSize(28).fontWeight(FontWeight.Bold).fontColor(this.textColor()).layoutWeight(1)
        Text(this.tab === 2 ? this.articles().length.toString() + ' 篇' : this.unreadCount().toString() + ' 未读')
          .fontSize(12).fontColor(this.secondaryColor())
      }.width('100%').margin({ top: 4, bottom: 1 })
      Search({ value: this.query, placeholder: '搜索标题、订阅与正文' }).height(46)
        .backgroundColor(this.surfaceColor()).fontColor(this.textColor()).borderRadius(23)
        .onChange((value: string) => { this.query = value; })
      Row({ space: 3 }) {
        this.pill('全部', !this.unreadOnly, () => { this.unreadOnly = false; })
        this.pill('只看未读', this.unreadOnly, () => { this.unreadOnly = true; })
        if (this.selectedFeed.length > 0) { this.pill('清除订阅筛选', false, () => { this.selectedFeed = ''; }) }
      }.width('100%')
      if (this.articles().length === 0) { this.emptyState(this.tab === 2) }
      ForEach(this.articles().slice(0, this.visibleLimit), (article: Article) => { this.articleCard(article) }, (article: Article) => article.id)
      if (this.articles().length > this.visibleLimit) {
        Button('加载更多文章').fontSize(13).fontColor(this.accentColor()).backgroundColor(this.surfaceColor())
          .width('100%').height(44).onClick(() => { this.visibleLimit += 40; })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private feedsPage() {
    Column({ space: 18 }) {
      Text('订阅').fontSize(30).fontWeight(FontWeight.Bold).fontColor(this.textColor()).width('100%')
      Text('保持好奇，也保持主动。').fontSize(14).fontColor(this.secondaryColor()).width('100%')
      Column({ space: 13 }) {
        Text('添加订阅源').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.textColor()).width('100%')
        TextInput({ text: this.feedUrl, placeholder: 'https://example.com/feed.xml' })
          .type(InputType.URL).height(48).fontColor(this.textColor()).backgroundColor(this.library.reader.darkMode ? '#283B49' : '#EEF4F4')
          .onChange((value: string) => { this.feedUrl = value; }).enabled(!this.busy && !this.demo)
        TextInput({ text: this.feedName, placeholder: '订阅名称（可选）' }).height(48)
          .fontColor(this.textColor()).backgroundColor(this.library.reader.darkMode ? '#283B49' : '#EEF4F4')
          .onChange((value: string) => { this.feedName = value; }).enabled(!this.busy && !this.demo)
        Button(this.busy ? '正在读取…' : '添加并获取文章').width('100%').height(46)
          .backgroundColor(this.accentColor()).fontColor(this.library.reader.darkMode ? '#173A32' : '#FFFFFF')
          .enabled(!this.busy && this.loaded && this.writable && !this.demo).onClick(() => { this.addFeed(); })
        Text('支持 HTTPS RSS 2.0 / Atom / RDF；填写最终订阅地址，暂不自动跟随跳转。')
          .fontSize(11).lineHeight(18).fontColor(this.secondaryColor()).width('100%')
      }.padding(21).backgroundColor(this.surfaceColor()).backgroundBlurStyle(this.blurStyle())
        .borderRadius(27).border({ width: 1, color: GlassTheme.stroke(this.library.reader.darkMode) })
      ForEach(this.library.feeds, (feed: Feed) => {
        Row({ space: 12 }) {
          Text('≋').fontSize(27).fontColor(this.accentColor()).width(34)
          Column({ space: 5 }) {
            Text(feed.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.textColor()).maxLines(1)
            Text(feed.url).fontSize(11).fontColor(this.secondaryColor()).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.alignItems(HorizontalAlign.Start).layoutWeight(1).onClick(() => {
            this.selectedFeed = feed.id; this.query = ''; this.tab = 0;
          })
          Button('移除').fontSize(12).height(40).fontColor(this.secondaryColor()).backgroundColor(Color.Transparent)
            .enabled(!this.busy && !this.demo).onClick(() => { this.removeFeed(feed); })
        }.width('100%').padding(18).backgroundColor(this.surfaceColor()).borderRadius(22)
      }, (feed: Feed) => feed.id)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private settingsPage() {
    Column({ space: 18 }) {
      Text('设置').fontSize(30).fontWeight(FontWeight.Bold).fontColor(this.textColor()).width('100%')
      Column({ space: 14 }) {
        Text('自己的模型，自己的选择').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.textColor()).width('100%')
        Text('仅在点击「总结」「逐段翻译」或「读取模型列表」时连接你配置的服务。文章会发送给该服务，并可能产生费用。')
          .fontSize(12).lineHeight(20).fontColor(this.secondaryColor()).width('100%')
        Text('OpenAI 兼容 Base URL').fontSize(12).fontColor(this.secondaryColor()).width('100%')
        TextInput({ text: this.baseUrl, placeholder: 'https://api.example.com/v1' }).type(InputType.URL)
          .fontColor(this.textColor()).onChange((value: string) => { this.baseUrl = value; }).enabled(!this.busy)
        Text(this.hasKey ? 'API Key · 已安全保存' : 'API Key · 尚未保存').fontSize(12).fontColor(this.secondaryColor()).width('100%')
        TextInput({ text: this.keyInput, placeholder: this.hasKey ? '输入新 Key 可替换已保存的 Key' : '输入你自己的 API Key' })
          .type(InputType.Password).showPasswordIcon(false).fontColor(this.textColor())
          .onChange((value: string) => { this.keyInput = value; }).enabled(!this.busy && !this.demo)
        Row({ space: 10 }) {
          Button('安全保存 Key').fontSize(12).backgroundColor(this.accentColor()).fontColor(this.library.reader.darkMode ? '#173A32' : '#FFFFFF')
            .enabled(!this.busy && !this.demo).onClick(() => { this.saveKey(); })
          Button('移除 Key').fontSize(12).backgroundColor(Color.Transparent).fontColor(this.secondaryColor())
            .enabled(!this.busy && this.hasKey && !this.demo).onClick(() => { this.clearKey(); })
        }.width('100%')
        TextInput({ text: this.translationModel, placeholder: '翻译模型 ID（单独配置）' }).fontColor(this.textColor())
          .onChange((value: string) => { this.translationModel = value; }).enabled(!this.busy)
        TextInput({ text: this.summaryModel, placeholder: '总结模型 ID（单独配置）' }).fontColor(this.textColor())
          .onChange((value: string) => { this.summaryModel = value; }).enabled(!this.busy)
        TextInput({ text: this.targetLanguage, placeholder: '目标语言，如 简体中文' }).fontColor(this.textColor())
          .onChange((value: string) => { this.targetLanguage = value; }).enabled(!this.busy)
        Row({ space: 10 }) {
          Button('读取模型列表').fontSize(12).fontColor(this.accentColor()).backgroundColor(Color.Transparent)
            .enabled(!this.busy && this.hasKey && !this.demo).onClick(() => { this.loadModels(); })
          Button('保存模型设置').fontSize(12).fontColor(this.library.reader.darkMode ? '#173A32' : '#FFFFFF').backgroundColor(this.accentColor())
            .enabled(!this.busy && !this.demo && this.writable).onClick(() => { this.saveSettings(); })
        }.width('100%')
        ForEach(this.models, (model: string) => {
          Button(model).fontSize(12).width('100%').fontColor(this.accentColor()).backgroundColor(Color.Transparent)
            .onClick(() => { this.chooseModel(model); })
        }, (model: string) => model)
      }.padding(21).backgroundColor(this.surfaceColor()).backgroundBlurStyle(this.blurStyle())
        .borderRadius(27).border({ width: 1, color: GlassTheme.stroke(this.library.reader.darkMode) })
      Column({ space: 16 }) {
        Text('阅读与外观').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.textColor()).width('100%')
        Row() {
          Text('深色模式').fontSize(14).fontColor(this.textColor()).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.library.reader.darkMode }).selectedColor('#559F8E').enabled(!this.busy)
            .onChange((value: boolean) => { this.changeAppearance(value, this.library.reader.reduceTransparency, this.library.reader.fontSize); })
        }.width('100%')
        Row() {
          Column({ space: 4 }) {
            Text('降低透明度').fontSize(14).fontColor(this.textColor())
            Text('关闭模糊效果，增加对比度').fontSize(11).fontColor(this.secondaryColor())
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.library.reader.reduceTransparency }).selectedColor('#559F8E').enabled(!this.busy)
            .onChange((value: boolean) => { this.changeAppearance(this.library.reader.darkMode, value, this.library.reader.fontSize); })
        }.width('100%')
        Row() {
          Text('正文字号').fontSize(14).fontColor(this.textColor()).layoutWeight(1)
          Button('A−').fontSize(13).backgroundColor(Color.Transparent).fontColor(this.accentColor())
            .enabled(this.library.reader.fontSize > 14 && !this.busy).onClick(() => {
              this.changeAppearance(this.library.reader.darkMode, this.library.reader.reduceTransparency, this.library.reader.fontSize - 1);
            })
          Text(this.library.reader.fontSize.toString()).fontSize(14).fontColor(this.textColor())
          Button('A+').fontSize(13).backgroundColor(Color.Transparent).fontColor(this.accentColor())
            .enabled(this.library.reader.fontSize < 28 && !this.busy).onClick(() => {
              this.changeAppearance(this.library.reader.darkMode, this.library.reader.reduceTransparency, this.library.reader.fontSize + 1);
            })
        }.width('100%')
      }.padding(21).backgroundColor(this.surfaceColor()).borderRadius(27)
      Text('涟读 Ripple Reader 0.1.0 · 非官方独立客户端\nArkTS + ArkUI 原生界面 · 无遥测\n首版仅本地订阅，不接入 Folo 账号与云端同步。')
        .fontSize(11).lineHeight(19).fontColor(this.secondaryColor()).width('100%').padding({ left: 6, bottom: 10 })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private readerPage(article: Article) {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Button('‹ 返回').height(44).fontSize(14).fontColor(this.accentColor()).backgroundColor(Color.Transparent)
          .onClick(() => { this.selectedArticle = ''; })
        Blank()
        Button(article.starred ? '◈ 已收藏' : '◇ 收藏').height(44).fontSize(13).fontColor(this.accentColor())
          .backgroundColor(this.surfaceColor()).enabled(!this.busy).onClick(() => { this.toggleStar(article); })
        Button('原文 ↗').height(44).fontSize(13).fontColor(this.accentColor()).backgroundColor(Color.Transparent)
          .onClick(() => { this.openOriginal(article); })
      }.width('100%').padding({ left: 12, right: 18, top: 12, bottom: 12 })
      Scroll() {
        Column({ space: 22 }) {
          this.messageBar()
          Text(article.feedTitle + '  ·  ' + this.dateLabel(article.publishedAt)).fontSize(12).fontColor(this.accentColor()).width('100%')
          Text(article.title).fontSize(30).fontWeight(FontWeight.Bold).lineHeight(42).fontColor(this.textColor()).width('100%')
          if (article.author.length > 0) { Text(article.author).fontSize(13).fontColor(this.secondaryColor()).width('100%') }
          Row({ space: 10 }) {
            Button('✦ AI 总结').fontSize(13).fontColor(this.accentColor()).backgroundColor(this.surfaceColor())
              .enabled(!this.busy).onClick(() => { this.runAi(false); })
            Button('⇄ 逐段翻译').fontSize(13).fontColor(this.accentColor()).backgroundColor(this.surfaceColor())
              .enabled(!this.busy).onClick(() => { this.runAi(true); })
          }.width('100%')
          if (article.summary.length > 0) {
            Column({ space: 10 }) {
              Text('✦ AI 摘要').fontSize(12).fontColor(this.accentColor()).fontWeight(FontWeight.Bold).width('100%')
              Text(article.summary).fontSize(15).lineHeight(26).fontColor(this.textColor()).copyOption(CopyOptions.LocalDevice).width('100%')
              Text('由所选模型生成，请以原文为准。').fontSize(10).fontColor(this.secondaryColor()).width('100%')
            }.padding(20).backgroundColor(this.surfaceColor()).backgroundBlurStyle(this.blurStyle()).borderRadius(22)
          }
          if (article.paragraphs.length === 0) {
            Text('该订阅源未提供正文，请点击右上角「原文」阅读。').fontSize(16).lineHeight(28).fontColor(this.secondaryColor())
          }
          ForEach(article.paragraphs, (paragraph: string, index: number) => {
            Column({ space: 12 }) {
              Text(paragraph).fontSize(this.library.reader.fontSize).lineHeight(this.library.reader.fontSize * 1.8)
                .fontColor(this.textColor()).width('100%').copyOption(CopyOptions.LocalDevice)
              if (index < article.translations.length) {
                Text(article.translations[index]).fontSize(this.library.reader.fontSize - 1).lineHeight(this.library.reader.fontSize * 1.8)
                  .fontColor(this.accentColor()).width('100%').padding({ left: 13, top: 4, bottom: 4 })
                  .border({ width: { left: 2 }, color: this.library.reader.darkMode ? '#476C63' : '#B8DAD0' })
                  .copyOption(CopyOptions.LocalDevice)
              }
            }.width('100%')
          }, (paragraph: string, index: number) => index.toString() + ':' + paragraph.substring(0, 24))
          Text('读到这里，也是一种收获。').fontSize(12).fontColor(this.secondaryColor()).padding({ top: 24, bottom: 40 })
        }.width('100%').padding({ left: 25, right: 25, top: 12 }).alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).scrollBar(BarState.Off)
    }.width('100%').height('100%')
  }

  @Builder
  private navItem(label: string, icon: string, index: number) {
    Button() {
      Column({ space: 4 }) {
        Text(icon).fontSize(22).fontWeight(this.tab === index ? FontWeight.Bold : FontWeight.Regular)
          .fontColor(this.tab === index ? this.accentColor() : this.secondaryColor())
        Text(label).fontSize(10).fontWeight(this.tab === index ? FontWeight.Bold : FontWeight.Regular)
          .fontColor(this.tab === index ? this.accentColor() : this.secondaryColor())
      }.width('100%').height(52).justifyContent(FlexAlign.Center)
    }.layoutWeight(1).height(58).borderRadius(23)
      .backgroundColor(this.tab === index ? (this.library.reader.darkMode ? '#354F4C' : '#A6E1F1E9') : Color.Transparent)
      .onClick(() => {
        this.tab = index;
        this.visibleLimit = 40;
        this.selectedFeed = '';
        this.query = '';
        this.unreadOnly = false;
      }).accessibilityText(label)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      this.backdrop()
      if (this.selectedArticle.length > 0 && this.currentArticle() !== undefined) {
        this.readerPage(this.currentArticle() as Article)
      } else {
        Column({ space: 0 }) {
          this.header()
          if (this.demo) {
            Row() {
              Text('演示模式 · 不修改真实阅读库').fontSize(11).fontColor(this.accentColor()).layoutWeight(1)
              Button('返回阅读库').fontSize(11).height(34).fontColor(this.accentColor()).backgroundColor(Color.Transparent)
                .onClick(() => { this.endDemo(); })
            }.padding({ left: 25, right: 20 }).width('100%')
          }
          if (!this.loaded) {
            LoadingProgress().width(42).height(42).color(this.accentColor()).margin({ top: 80 })
          } else {
            Scroll() {
              Column() {
                this.messageBar()
                if (this.tab === 1) { this.feedsPage() }
                else if (this.tab === 3) { this.settingsPage() }
                else { this.readingList() }
              }.padding({ left: 21, right: 21, bottom: 106 }).width('100%')
            }.layoutWeight(1).scrollBar(BarState.Off)
          }
        }.width('100%').height('100%')
        Row({ space: 3 }) {
          this.navItem('阅读', '≋', 0)
          this.navItem('订阅', '⊞', 1)
          this.navItem('收藏', '◇', 2)
          this.navItem('设置', '⚙', 3)
        }.padding(7).width('90%').constraintSize({ maxWidth: 500 }).height(73)
          .backgroundColor(this.surfaceColor()).backgroundBlurStyle(this.blurStyle())
          .borderRadius(33).border({ width: 1, color: GlassTheme.stroke(this.library.reader.darkMode) })
          .shadow({ radius: 25, color: '#19243A52', offsetY: 8 }).margin({ bottom: 16 })
      }
    }.width('100%').height('100%').backgroundColor(GlassTheme.background(this.library.reader.darkMode))
  }
}
