import {
  ClipboardCheck,
  Fingerprint,
  FolderTree,
  Mail,
  MessagesSquare,
  MonitorSmartphone,
  Server,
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
