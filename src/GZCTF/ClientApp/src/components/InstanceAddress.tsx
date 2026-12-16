import { ActionIcon, Anchor, Divider, Group, Text, TextInput, Tooltip } from '@mantine/core'
import { useClipboard } from '@mantine/hooks'
import { showNotification } from '@mantine/notifications'
import { mdiCheck, mdiContentCopy, mdiOpenInNew, mdiServerNetwork, mdiTransitConnectionVariant } from '@mdi/js'
import { Icon } from '@mdi/react'
import { WsrxState } from '@xdsec/wsrx'
import { FC, useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { HandleWsrxError, useWsrx } from '@Components/WsrxProvider'
import { getProxyUrl as getProxyEntry } from '@Utils/Shared'
import { useConfig } from '@Hooks/useConfig'
import { ContainerPortMappingType } from '@Api'
import classes from '@Styles/InstanceEntry.module.css'
import misc from '@Styles/Misc.module.css'

interface InstanceAddressProps {
  instanceEntry: string
  entryIndex?: number
  adminPort?: number | null
  isPreview?: boolean
  compactLabel?: boolean
  label?: string
}

export const InstanceAddress: FC<InstanceAddressProps> = ({
  instanceEntry,
  entryIndex = 0,
  adminPort,
  isPreview,
  compactLabel,
  label,
}) => {
  const { t } = useTranslation()
  const { wsrx, wsrxState, wsrxOptions } = useWsrx()

  const { config } = useConfig()
  const clipBoard = useClipboard()

  const [forceShowOriginal, setForceShowOriginal] = useState(false)
  const isPlatformProxy =
    config.portMapping === ContainerPortMappingType.PlatformProxy &&
    instanceEntry.length === 36 &&
    !instanceEntry.includes(':')
  const originalEntry = isPlatformProxy ? getProxyEntry(instanceEntry, isPreview, entryIndex) : instanceEntry
  const primary = entryIndex === 0
  const entryLabel = t('challenge.content.instance.entry.label')

  const localTraffic = wsrx.list().find((traffic) => traffic.remote === originalEntry)
  const [localEntry, setLocalEntry] = useState(localTraffic?.local ?? '')

  // is wsrx is ready to use
  const isWsrxUsable = isPlatformProxy && wsrxState === WsrxState.Usable
  // to show original entry
  const useOriginal = !!localTraffic && forceShowOriginal

  useEffect(() => {
    if (!originalEntry || !isWsrxUsable) return

    const localAddr = wsrxOptions.allowLan ? '0.0.0.0:0' : '127.0.0.1:0'

    const requestProxy = async () => {
      try {
        const traffic = await wsrx.add({
          label,
          remote: originalEntry,
          local: localAddr,
        })
        setLocalEntry(traffic.local)
      } catch (err) {
        HandleWsrxError(err, t)
      }
    }

    requestProxy()
  }, [originalEntry, isWsrxUsable, label, wsrxOptions.allowLan])

  const useLocal = isWsrxUsable && !!localEntry && !useOriginal
  const entry = useLocal ? localEntry : originalEntry
  const entryIsWss = isPlatformProxy && !useLocal

  const onCopyEntry = () => {
    clipBoard.copy(entry)

    showNotification({
      color: 'teal',
      title: entryIsWss ? t('challenge.notification.instance.copied.url.title') : undefined,
      message: entryIsWss
        ? t('challenge.notification.instance.copied.url.message')
        : t('challenge.notification.instance.copied.entry'),
      icon: <Icon path={mdiCheck} size={1} />,
    })
  }

  return (
    <TextInput
      aria-label={entryLabel + ' ' + (entryIndex + 1)}
      label={
        (primary || isPreview) && (
          <Text size="sm" fw="bold">
            {compactLabel && adminPort
              ? 'TCP ' + adminPort
              : entryLabel + (isPreview && adminPort ? ' · TCP ' + adminPort : '')}
          </Text>
        )
      }
      description={
        primary &&
        isPlatformProxy &&
        !isPreview && (
          <Text span size="sm">
            {t('challenge.content.instance.entry.description.proxy')}
            &nbsp;
            <Anchor href="https://github.com/XDSEC/WebSocketReflectorX/releases" target="_blank" rel="noreferrer">
              {t('challenge.content.instance.entry.description.anchor')}
            </Anchor>
          </Text>
        )
      }
      leftSection={
        <Icon
          path={mdiServerNetwork}
          size={1}
          data-proxied={(isWsrxUsable && !useOriginal) || undefined}
          className={classes.icon}
        />
      }
      value={entry}
      readOnly
      classNames={{ input: misc.ffmono }}
      rightSection={
        <Group gap={2}>
          <Divider orientation="vertical" pr={4} />
          {isWsrxUsable && (
            <Tooltip
              label={
                forceShowOriginal
                  ? t('challenge.button.instance.show.proxied')
                  : t('challenge.button.instance.show.original')
              }
              withArrow
            >
              <ActionIcon onClick={() => setForceShowOriginal((prev) => !prev)}>
                <Icon path={mdiTransitConnectionVariant} size={1} />
              </ActionIcon>
            </Tooltip>
          )}
          <Tooltip label={t('common.button.copy')} withArrow>
            <ActionIcon onClick={onCopyEntry}>
              <Icon path={mdiContentCopy} size={1} />
            </ActionIcon>
          </Tooltip>
          <Tooltip label={t('challenge.content.instance.open.web')} withArrow>
            <ActionIcon
              disabled={entryIsWss}
              component="a"
              href={
                entryIsWss
                  ? '#'
                  : `http://${useLocal && wsrxOptions.allowLan ? entry.replace('0.0.0.0', '127.0.0.1') : entry}`
              }
              target={entryIsWss ? undefined : '_blank'}
              rel="noreferrer"
            >
              <Icon path={mdiOpenInNew} size={1} />
            </ActionIcon>
          </Tooltip>
        </Group>
      }
      rightSectionWidth={isWsrxUsable ? '6.5rem' : '5rem'}
    />
  )
}
