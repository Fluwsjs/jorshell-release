import {
  Building2,
  ClipboardCheck,
  DatabaseBackup,
  Fingerprint,
  FolderTree,
  Key,
  KeyRound,
  Lock,
  LockOpen,
  Mail,
  Mailbox,
  MessagesSquare,
  MonitorSmartphone,
  Server,
  ShieldAlert,
  ShieldCheck,
  UserMinus,
  UserPlus,
  UserRound,
  Users,
  Workflow,
  type LucideIcon,
} from 'lucide-react';

export interface ProductInfo {
  name: string;
  icon: LucideIcon;
  /** Only available for tenants with isHybrid = true. */
  hybridOnly?: boolean;
}

export const PRODUCTS: ProductInfo[] = [
  { name: 'Entra ID', icon: Fingerprint },
  { name: 'Exchange', icon: Mail },
  { name: 'Teams', icon: MessagesSquare },
  { name: 'SharePoint', icon: FolderTree },
  { name: 'Intune', icon: MonitorSmartphone },
  { name: 'AD', icon: Server, hybridOnly: true },
  { name: 'Configuratie', icon: DatabaseBackup },
  { name: 'Assessment', icon: ClipboardCheck },
  { name: 'Workflows', icon: Workflow },
];

export function productInfo(name: string): ProductInfo | undefined {
  return PRODUCTS.find((p) => p.name === name);
}

/**
 * Icons an action may name in action.json ("icon": "key").
 * shortcut: a fixed list to keep the bundle small, add a name here when an action needs another icon.
 */
const ACTION_ICONS: Record<string, LucideIcon> = {
  key: Key,
  'key-round': KeyRound,
  lock: Lock,
  'lock-open': LockOpen,
  mail: Mail,
  mailbox: Mailbox,
  'shield-alert': ShieldAlert,
  'shield-check': ShieldCheck,
  user: UserRound,
  'user-minus': UserMinus,
  'user-plus': UserPlus,
  users: Users,
};

/** The icon of an action: its own from action.json, else the icon of its product. */
export function actionIcon(action: { icon?: string | null; product: string }): LucideIcon {
  return (action.icon ? ACTION_ICONS[action.icon] : undefined) ?? productInfo(action.product)?.icon ?? Building2;
}
