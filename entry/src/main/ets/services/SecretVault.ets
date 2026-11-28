import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { ServiceError } from './ServiceError';

const ALIAS: string = 'ripple.reader.ai.api-key.v1';

export class SecretVault {
  // One process-wide queue also covers callers using more than one instance.
  private static pending: Promise<void> = Promise.resolve();

  constructor(context: common.Context) {
    // ASSET scopes records to the calling application; it takes no Context.
  }

  async read(): Promise<string> {
    const operation: Promise<string> = SecretVault.pending.then(() => this.readStored());
    SecretVault.pending = operation.then(() => {}, () => {});
    return operation;
  }

  async write(key: string): Promise<void> {
    const operation: Promise<void> = SecretVault.pending.then(() => this.writeStored(key));
    SecretVault.pending = operation.then(() => {}, () => {});
    return operation;
  }

  async clear(): Promise<void> {
    const operation: Promise<void> = SecretVault.pending.then(() => this.clearStored());
    SecretVault.pending = operation.then(() => {}, () => {});
    return operation;
  }

  private aliasQuery(): asset.AssetMap {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, new util.TextEncoder().encodeInto(ALIAS));
    return query;
  }

  private async readStored(): Promise<string> {
    try {
      const query: asset.AssetMap = this.aliasQuery();
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      query.set(asset.Tag.RETURN_LIMIT, 1);
      const result: Array<asset.AssetMap> = await asset.query(query);
      if (result.length !== 1) {
        throw new ServiceError('VAULT_DATA', '安全存储中的密钥数据异常，请重新保存密钥。');
      }
      const bytes = result[0].get(asset.Tag.SECRET);
      if (!(bytes instanceof Uint8Array) || bytes.byteLength === 0 || bytes.byteLength >= 1024) {
        throw new ServiceError('VAULT_DATA', '安全存储中的密钥数据异常，请重新保存密钥。');
      }
      try {
        return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes);
      } finally {
        bytes.fill(0);
      }
    } catch (error) {
      if (error instanceof ServiceError) {
        throw error;
      }
      if ((error as BusinessError).code === 24000002) {
        return '';
      }
      throw new ServiceError('VAULT_READ', '无法读取安全存储，请解锁设备后重试。');
    }
  }

  private async writeStored(key: string): Promise<void> {
    // Header-safe ASCII also guarantees ASSET's strict <1024-byte secret limit.
    if (!/^[\x21-\x7e]{1,1023}$/.test(key)) {
      throw new ServiceError('KEY_FORMAT', 'API 密钥须为 1–1023 个可见英文字符，且不含空格或换行。');
    }
    const bytes: Uint8Array = new util.TextEncoder().encodeInto(key);
    try {
      const attributes: asset.AssetMap = this.aliasQuery();
      attributes.set(asset.Tag.SECRET, bytes);
      attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
      attributes.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
      attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
      await asset.add(attributes);
    } catch (_) {
      throw new ServiceError('VAULT_WRITE', '密钥未能保存到安全存储，请解锁设备后重试。');
    } finally {
      bytes.fill(0);
    }
  }

  private async clearStored(): Promise<void> {
    try {
      await asset.remove(this.aliasQuery());
    } catch (error) {
      if ((error as BusinessError).code !== 24000002) {
        throw new ServiceError('VAULT_CLEAR', '无法删除安全存储中的密钥，请解锁设备后重试。');
      }
    }
  }
}
