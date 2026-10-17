import {
  createCipheriv,
  createDecipheriv,
  createHash,
  randomBytes,
} from "node:crypto";
import Redis from "ioredis";
export type Session = {
  createdAt: number;
  accessToken: string;
  refreshToken: string;
  csrf: string;
  expiresAt: number;
};
export interface Store {
  get(id: string): Promise<Session | null>;
  create(id: string, s: Session): Promise<void>;
  replace(id: string, previous: string, s: Session): Promise<boolean>;
  remove(id: string): Promise<void>;
  lock(id: string, owner: string): Promise<boolean>;
  unlock(id: string, owner: string): Promise<void>;
}
export function encryptionKey() {
  const key = Buffer.from(process.env.ADMIN_SESSION_KEY ?? "", "base64");
  if (key.length !== 32)
    throw Error("ADMIN_SESSION_KEY doit contenir 32 octets encodés en base64.");
  return key;
}
export function seal(s: Session, key: Buffer) {
  const iv = randomBytes(12),
    cipher = createCipheriv("aes-256-gcm", key, iv);
  const data = Buffer.concat([
    cipher.update(JSON.stringify(s), "utf8"),
    cipher.final(),
  ]);
  return Buffer.concat([iv, cipher.getAuthTag(), data]).toString("base64");
}
export function unseal(text: string, key: Buffer): Session {
  const value = Buffer.from(text, "base64"),
    decipher = createDecipheriv("aes-256-gcm", key, value.subarray(0, 12));
  decipher.setAuthTag(value.subarray(12, 28));
  return JSON.parse(
    Buffer.concat([
      decipher.update(value.subarray(28)),
      decipher.final(),
    ]).toString("utf8"),
  ) as Session;
}
export class RedisSessionStore implements Store {
  constructor(
    readonly redis: Redis,
    readonly key: Buffer,
    readonly prefix = "miadounou:admin-bff:session:",
  ) {}
  private name(id: string) {
    return this.prefix + createHash("sha256").update(id).digest("hex");
  }
  async get(id: string) {
    const v = await this.redis.get(this.name(id));
    if (!v) return null;
    const s = unseal(v, this.key);
    if (s.expiresAt <= Date.now()) {
      await this.remove(id);
      return null;
    }
    return s;
  }
  async create(id: string, s: Session) {
    await this.redis.set(
      this.name(id),
      seal(s, this.key),
      "PX",
      Math.max(1, s.expiresAt - Date.now()),
    );
  }
  async replace(id: string, previous: string, s: Session) {
    const name = this.name(id),
      raw = await this.redis.get(name);
    if (!raw || unseal(raw, this.key).accessToken !== previous) return false;
    return (
      Number(
        await this.redis.eval(
          "if redis.call('GET',KEYS[1]) == ARGV[1] then redis.call('SET',KEYS[1],ARGV[2],'PX',ARGV[3]); return 1 else return 0 end",
          1,
          name,
          raw,
          seal(s, this.key),
          Math.max(1, s.expiresAt - Date.now()),
        ),
      ) === 1
    );
  }
  async remove(id: string) {
    await this.redis.del(this.name(id));
  }
  async lock(id: string, owner: string) {
    return (
      (await this.redis.set(
        this.name(id) + ":lock",
        owner,
        "PX",
        60000,
        "NX",
      )) === "OK"
    );
  }
  async unlock(id: string, owner: string) {
    await this.redis.eval(
      "if redis.call('GET',KEYS[1]) == ARGV[1] then return redis.call('DEL',KEYS[1]) else return 0 end",
      1,
      this.name(id) + ":lock",
      owner,
    );
  }
}
let singleton: RedisSessionStore | undefined;
export function sessionStore() {
  if (!singleton) {
    const key = encryptionKey();
    const redis = new Redis(
      process.env.ADMIN_REDIS_URL ?? "redis://127.0.0.1:6380/0",
      {
        maxRetriesPerRequest: 0,
        retryStrategy: () => null,
        connectTimeout: 5000,
        commandTimeout: 5000,
      },
    );
    redis.on("error", () => {});
    singleton = new RedisSessionStore(
      redis,
      key,
      process.env.ADMIN_SESSION_NAMESPACE ?? "miadounou:admin-bff:session:",
    );
  }
  return singleton;
}
