import {
  Activity,
  Bug,
  Building2,
  Calculator,
  ClipboardCheck,
  Dices,
  FileSearch,
  Fingerprint,
  FolderTree,
  Globe,
  Key,
  KeyRound,
  Link,
  Lock,
  LockOpen,
  Mail,
  Mailbox,
  MapPin,
  Network,
  MessagesSquare,
  MonitorSmartphone,
  Plug,
  Route,
  Server,
  ShieldAlert,
  ShieldBan,
  ShieldCheck,
  UserMinus,
  UserPlus,
  UserRound,
  Users,
  Wifi,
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
  activity: Activity,
  bug: Bug,
  calculator: Calculator,
  dices: Dices,
  'file-search': FileSearch,
  globe: Globe,
  key: Key,
  'key-round': KeyRound,
  link: Link,
  lock: Lock,
  'lock-open': LockOpen,
  mail: Mail,
  mailbox: Mailbox,
  'map-pin': MapPin,
  network: Network,
  plug: Plug,
  route: Route,
  'shield-alert': ShieldAlert,
  'shield-ban': ShieldBan,
  'shield-check': ShieldCheck,
  user: UserRound,
  'user-minus': UserMinus,
  'user-plus': UserPlus,
  users: Users,
  wifi: Wifi,
};

/** The icon of an action: its own from action.json, else the icon of its product. */
export function actionIcon(action: { icon?: string | null; product: string }): LucideIcon {
  return (action.icon ? ACTION_ICONS[action.icon] : undefined) ?? productInfo(action.product)?.icon ?? Building2;
}
