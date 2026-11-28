import { http } from '@kit.NetworkKit';
import { url, util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { ServiceError } from './ServiceError';

interface PublicHeaders {
  Accept: string;
  'Content-Type': string;
}

interface AuthorizedHeaders extends PublicHeaders {
  Authorization: string;
}

export const MAX_RESPONSE_BYTES: number = 2 * 1024 * 1024;
const MAX_REQUEST_BYTES: number = 256 * 1024;

// API 23+: maxRedirects: 0 is documented to disable every redirect.
// Never retry a POST or follow a Location header, including within one origin.
export class HttpClient {
  async request(address: string, method: 'GET' | 'POST', body: string = '',
    apiKey: string = ''): Promise<string> {
    let endpoint: url.URL;
    try {
      endpoint = url.URL.parseURL(address);
    } catch (_) {
      throw new ServiceError('URL', '网址格式无效，请检查后重试。');
    }
    if (endpoint.protocol !== 'https:' || endpoint.hostname.length === 0 ||
      endpoint.username.length > 0 || endpoint.password.length > 0 ||
      endpoint.hash.length > 0 || address.length > 8192 || /[\u0000-\u0020\u007f]/.test(address)) {
      throw new ServiceError('HTTPS', '请使用不含账号、密码或片段的 HTTPS 网址。');
    }
    if (method !== 'GET' && method !== 'POST') {
      throw new ServiceError('METHOD', '不支持此请求方式。');
    }
    if ((method === 'GET' && body.length > 0) ||
      new util.TextEncoder().encodeInto(body).byteLength > MAX_REQUEST_BYTES) {
      throw new ServiceError('REQUEST_LIMIT', '请求内容过长，请缩短内容后重试。');
    }
    if (apiKey.length > 0 && (!/^[\x21-\x7e]+$/.test(apiKey) || apiKey.length > 1023)) {
      throw new ServiceError('KEY_FORMAT', 'API 密钥格式无效，请重新填写。');
    }
    const publicHeaders: PublicHeaders = {
      Accept: 'application/json, application/atom+xml, application/rss+xml, application/xml, text/xml, */*',
      'Content-Type': 'application/json'
    };
    const authorizedHeaders: AuthorizedHeaders = {
      Accept: 'application/json',
      'Content-Type': 'application/json',
      Authorization: 'Bearer ' + apiKey
    };
    const options: http.HttpRequestOptions = {
      method: method === 'GET' ? http.RequestMethod.GET : http.RequestMethod.POST,
      header: apiKey.length > 0 ? authorizedHeaders : publicHeaders,
      expectDataType: http.HttpDataType.STRING,
      usingCache: false,
      connectTimeout: 15000,
      readTimeout: 45000,
      maxLimit: MAX_RESPONSE_BYTES,
      maxRedirects: 0
    };
    if (method === 'POST' && body.length > 0) {
      options.extraData = body;
    }
    const task: http.HttpRequest = this.createTask();
    try {
      const response: http.HttpResponse = await task.request(endpoint.href, options);
      if (response.responseCode >= 300 && response.responseCode < 400) {
        throw new ServiceError('REDIRECT', '服务要求跳转。为保护数据，请填写最终 HTTPS 网址。');
      }
      if (response.responseCode < 200 || response.responseCode >= 300) {
        if (response.responseCode === 401 || response.responseCode === 403) {
          throw new ServiceError('AUTH', '服务拒绝访问，请检查 API 密钥和访问权限。');
        }
        if (response.responseCode === 429) {
          throw new ServiceError('RATE_LIMIT', '请求过于频繁或服务额度不足，请稍后重试。');
        }
        throw new ServiceError('HTTP', '服务请求失败（HTTP ' + response.responseCode.toString() + '），请稍后重试。');
      }
      if (typeof response.result !== 'string') {
        throw new ServiceError('RESPONSE_TYPE', '服务返回了无法读取的数据。');
      }
      const result: string = response.result as string;
      if (new util.TextEncoder().encodeInto(result).byteLength > MAX_RESPONSE_BYTES) {
        throw new ServiceError('RESPONSE_LIMIT', '服务返回内容超过 2 MiB 限制。');
      }
      return result;
    } catch (error) {
      if (error instanceof ServiceError) {
        throw error;
      }
      const code: number = (error as BusinessError).code;
      if (code === 2300028) {
        throw new ServiceError('TIMEOUT', '网络请求超时，请检查网络后重试。');
      }
      if (code === 2300047) {
        throw new ServiceError('REDIRECT', '服务要求跳转。为保护数据，请填写最终 HTTPS 网址。');
      }
      if (code === 2300063) {
        throw new ServiceError('RESPONSE_LIMIT', '服务返回内容超过 2 MiB 限制。');
      }
      throw new ServiceError('NETWORK', '网络连接失败，请检查网址、网络和证书后重试。');
    } finally {
      try {
        task.destroy();
      } catch (_) {
        throw new ServiceError('NETWORK_CLEANUP', '网络请求资源释放失败，请重启应用后重试。');
      }
    }
  }

  private createTask(): http.HttpRequest {
    try {
      return http.createHttp();
    } catch (_) {
      throw new ServiceError('NETWORK_INIT', '无法启动网络请求，请稍后重试。');
    }
  }
}
